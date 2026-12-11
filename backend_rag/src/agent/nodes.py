import json
import re
from langchain_ollama import ChatOllama
from langchain_core.messages import SystemMessage, HumanMessage
from config import settings
from agent.state import AgentState
from agent.guardrails import (
    check_input_safety,
    sanitize_output,
    MSG_SECURITY_ALERT,
    MSG_OUT_OF_SCOPE,
    MSG_NOT_FOUND,
)

# Instance unique conservée en RAM (keep_alive=-1) avec reasoning=False pour la vitesse CPU
llm = ChatOllama(
    model=settings.llm_model,
    base_url=settings.ollama_base_url,
    num_ctx=8192,
    temperature=0.1,
    reasoning=False,
    keep_alive=-1,
)

FULL_PAGE_KEYWORDS = (
    "schéma", "schema", "organigramme", "filière", "filieres", "filières",
    "cursus", "carte", "campus", "chiffres", "infographie", "tableau", "programme"
)


def _extract_json(raw_text: str) -> dict:
    """Nettoie les balises de réflexion (<think>) et extrait le premier objet JSON valide de la réponse LLM."""
    cleaned = re.sub(r"<think>.*?</think>", "", raw_text, flags=re.DOTALL).strip()
    match = re.search(r"\{.*\}", cleaned, flags=re.DOTALL)
    if not match:
        return {}
    try:
        return json.loads(match.group(0))
    except json.JSONDecodeError:
        return {}


async def guardrail_and_rewrite_node(state: AgentState, mcp_tools: dict) -> dict:
    """Vérifie la sécurité d'entrée via guardrails, charge l'historique MCP et reformule la question si nécessaire."""
    question = state["raw_question"].strip()
    traces = list(state.get("status_trace", []))

    # 1. Validation d'entrée déléguée à guardrails.py
    is_safe, error_msg = check_input_safety(question)
    if not is_safe:
        traces.append("Blocage sécurité / périmètre (guardrails)")
        return {
            "is_blocked": True,
            "final_answer": error_msg,
            "status_trace": traces,
        }

    # 2. Chargement historique via MCP memory_server
    history_tool = mcp_tools["get_chat_history"]
    history_raw = await history_tool.ainvoke({"session_id": state["session_id"], "limit": 4})
    history = json.loads(history_raw) if isinstance(history_raw, str) else history_raw

    # 3. Réécriture contextuelle uniquement si un historique existe
    standalone = question
    if history:
        traces.append("Reformulation contextuelle via historique")
        hist_txt = "\n".join(f"{m['role']}: {m['content']}" for m in history[-4:])
        prompt = (
            "Reformule la dernière question utilisateur en une question autonome claire en français "
            "en utilisant l'historique si nécessaire. Ne réponds pas à la question, renvoie uniquement la question reformulée.\n\n"
            f"Historique:\n{hist_txt}\n\nQuestion: {question}"
        )
        res = await llm.ainvoke([HumanMessage(content=prompt)])
        candidate = sanitize_output(res.content)
        if candidate and candidate != MSG_SECURITY_ALERT:
            standalone = candidate

    return {
        "is_blocked": False,
        "chat_history": history,
        "standalone_question": standalone,
        "status_trace": traces,
    }


async def agent_planner_node(state: AgentState, mcp_tools: dict) -> dict:
    """Planifie et exécute les recherches multimodales (CLIP image/texte et BGE-M3) via les outils MCP."""
    traces = list(state.get("status_trace", []))
    question = state["standalone_question"]
    temp_img = state.get("temp_image_path")
    prefer_full_page = any(kw in question.lower() for kw in FULL_PAGE_KEYWORDS)

    contexts: list[dict] = []
    visual_info = None
    matched_img_fn = None

    # 1. Si l'utilisateur a joint une image -> CLIP image->image via MCP
    if temp_img:
        traces.append("Recherche visuelle CLIP (image -> image)")
        vis_raw = await mcp_tools["search_visual_match"].ainvoke({"image_path": temp_img})
        vis_data = json.loads(vis_raw) if isinstance(vis_raw, str) else vis_raw
        if vis_data.get("found"):
            visual_info = vis_data
            matched_img_fn = (
                vis_data.get("page_image_filename")
                if prefer_full_page and vis_data.get("page_image_filename")
                else (vis_data.get("image_filename") or vis_data.get("page_image_filename"))
            )
            contexts.append(
                {
                    "text": f"[Correspondance visuelle à {int(vis_data['score']*100)}%] {vis_data['page_text']}",
                    "source": vis_data["source"],
                    "page": vis_data["page"],
                    "score": vis_data["score"],
                }
            )

    # 2. Planification des sous-requêtes textuelles par le LLM
    traces.append("Planification et recherche documentaire MCP")
    plan_prompt = (
        "Tu es un planificateur RAG pour l'EMSI. Analyse la question et extrais 1 ou 2 requêtes de recherche courtes "
        "et indique si l'utilisateur demande explicitement à voir une image/photo/schéma.\n"
        'Réponds STRICTEMENT en JSON : {"queries": ["..."], "wants_image": false}\n\n'
        f"Question : {question}"
    )
    plan_res = await llm.ainvoke([HumanMessage(content=plan_prompt)])
    plan = _extract_json(plan_res.content)
    queries = plan.get("queries") or [question]

    for q in queries[:2]:
        docs_raw = await mcp_tools["search_text_docs"].ainvoke({"query": q, "top_k": 3})
        docs = json.loads(docs_raw) if isinstance(docs_raw, str) else docs_raw
        if isinstance(docs, list):
            contexts.extend(docs)

    # 3. Si l'utilisateur demande une illustration et aucune image n'est encore trouvée
    if plan.get("wants_image") and not matched_img_fn:
        traces.append("Recherche visuelle CLIP (texte -> image)")
        vis_raw = await mcp_tools["search_visual_match"].ainvoke({"text_query": question})
        vis_data = json.loads(vis_raw) if isinstance(vis_raw, str) else vis_raw
        if vis_data.get("found"):
            matched_img_fn = (
                vis_data.get("page_image_filename")
                if prefer_full_page and vis_data.get("page_image_filename")
                else (vis_data.get("image_filename") or vis_data.get("page_image_filename"))
            )

    # Déduplication simple (source, page)
    seen = set()
    unique_contexts = []
    for c in contexts:
        key = (c.get("source"), c.get("page"), c.get("text", "")[:60])
        if key not in seen:
            seen.add(key)
            unique_contexts.append(c)

    return {
        "retrieved_contexts": unique_contexts,
        "visual_match_info": visual_info,
        "matched_image_b64": matched_img_fn,
        "status_trace": traces,
    }


async def retrieval_grader_node(state: AgentState, mcp_tools: dict) -> dict:
    """Évalue la pertinence des passages récupérés (CRAG) et déclenche une recherche de secours si le score est faible."""
    traces = list(state.get("status_trace", []))
    contexts = state.get("retrieved_contexts", [])

    # Seuil aligné sur TEXT_SCORE_MIN=0.20 de ton Qdrant BGE-M3
    relevant = [c for c in contexts if c.get("score", 0) >= 0.25]
    if relevant:
        traces.append(f"CRAG Grader : {len(relevant)} passages pertinents retenus")
        return {"retrieved_contexts": relevant, "status_trace": traces}

    traces.append("CRAG Grader : pertinence faible, reformulation de secours")
    alt_query = f"EMSI {state['standalone_question']}"
    docs_raw = await mcp_tools["search_text_docs"].ainvoke({"query": alt_query, "top_k": 4})
    docs = json.loads(docs_raw) if isinstance(docs_raw, str) else docs_raw
    return {
        "retrieved_contexts": docs if isinstance(docs, list) else [],
        "status_trace": traces,
    }


async def generator_node(state: AgentState) -> dict:
    """Génère la réponse finale ancrée strictement dans le contexte validé avec la citation SOURCE_REF."""
    traces = list(state.get("status_trace", []))
    contexts = state.get("retrieved_contexts", [])
    feedback = state.get("judge_verdict", {}).get("feedback", "")

    if not contexts:
        traces.append("Aucun contexte pertinent trouvé")
        return {"draft_answer": MSG_NOT_FOUND, "status_trace": traces}

    traces.append("Génération de la réponse structurée")
    context_block = "\n\n".join(
        f"--- Document: {c['source']} | Page: {c['page']} ---\n{c['text']}"
        for c in contexts
    )

    sys_prompt = f"""Tu es l'assistant officiel de l'EMSI (École Marocaine des Sciences de l'Ingénieur).
Tu réponds UNIQUEMENT à partir du CONTEXTE FOURNI.

RÈGLES STRICTES :
1. FIDÉLITÉ : Chaque affirmation doit provenir du contexte textuel. N'invente jamais un nom, un titre ou un chiffre.
2. IDENTIFICATION VISUELLE : Si le contexte indique « Correspondance visuelle », identifie la personne ou le schéma en lisant son nom et sa fonction dans le texte de cette page associée.
3. EXHAUSTIVITÉ : Cite tous les éléments pertinents présents dans le contexte sans en omettre.
4. HORS-SUJET : Si la question ne concerne pas l'EMSI, réponds exactement : "{MSG_OUT_OF_SCOPE}"
5. INFORMATION ABSENTE : Si la réponse n'est pas dans le contexte, réponds exactement : "{MSG_NOT_FOUND}"
6. IMAGES : Ne génère JAMAIS de lien ou balise markdown d'image.
7. LANGUE : Réponds en français, de façon claire et structurée.
8. SOURCE PRINCIPALE : À la toute fin de ta réponse, sur une nouvelle ligne, indique obligatoirement :
SOURCE_REF: nom_du_fichier.pdf | numero_page"""

    user_content = f"CONTEXTE FOURNI :\n{context_block}\n\nQUESTION : {state['standalone_question']}"
    if feedback:
        user_content += f"\n\nCORRECTION EXIGÉE PAR L'AUDITEUR : {feedback}"

    res = await llm.ainvoke(
        [SystemMessage(content=sys_prompt), HumanMessage(content=user_content)]
    )
    answer = sanitize_output(res.content)
    return {"draft_answer": answer, "status_trace": traces}


async def llm_as_a_judge_node(state: AgentState) -> dict:
    """Audite la réponse générée (fidélité, complétude, exactitude de SOURCE_REF) et déclenche une régénération en cas d'erreur."""
    traces = list(state.get("status_trace", []))
    draft = state["draft_answer"]
    contexts = state.get("retrieved_contexts", [])

    if draft in (MSG_NOT_FOUND, MSG_OUT_OF_SCOPE, MSG_SECURITY_ALERT):
        return {
            "judge_verdict": {"is_grounded": True, "feedback": ""},
            "final_answer": draft,
            "status_trace": traces,
        }

    traces.append("Audit final par LLM-as-a-Judge")
    context_summary = "\n".join(
        f"[{c['source']} p.{c['page']}] {c['text'][:600]}" for c in contexts
    )

    judge_prompt = f"""Tu es un auditeur strict anti-hallucination (LLM-as-a-Judge).
Vérifie si la RÉPONSE CANDIDATE respecte ces 3 critères par rapport au CONTEXTE :
1. Toutes les affirmations factuelles (noms, fonctions, campus, filières) sont présentes dans le CONTEXTE.
2. Elle répond directement à la QUESTION.
3. Elle se termine par la ligne SOURCE_REF: fichier.pdf | page correspondant à un document du CONTEXTE.

CONTEXTE :
{context_summary}

QUESTION : {state['standalone_question']}

RÉPONSE CANDIDATE :
{draft}

Réponds STRICTEMENT en JSON : {{"is_grounded": true/false, "feedback": "raison précise si false"}}"""

    res = await llm.ainvoke([HumanMessage(content=judge_prompt)])
    verdict = _extract_json(res.content)
    is_grounded = bool(verdict.get("is_grounded", True))
    feedback = verdict.get("feedback", "")

    retry_count = state.get("retry_count", 0)
    if is_grounded:
        traces.append("LLM-as-a-Judge : Réponse validée ✅")
        return {
            "judge_verdict": {"is_grounded": True, "feedback": ""},
            "final_answer": draft,
            "status_trace": traces,
        }

    if retry_count < 1:
        traces.append(f"LLM-as-a-Judge : Rejet ({feedback}) -> Régénération")
        return {
            "judge_verdict": {"is_grounded": False, "feedback": feedback},
            "retry_count": retry_count + 1,
            "status_trace": traces,
        }

    traces.append("LLM-as-a-Judge : Échec après retry -> Fallback sécurisé")
    return {
        "judge_verdict": {"is_grounded": False, "feedback": feedback},
        "final_answer": MSG_NOT_FOUND,
        "status_trace": traces,
    }


async def finalize_and_save_node(state: AgentState, mcp_tools: dict) -> dict:
    """Enregistre l'échange validé dans la mémoire conversationnelle MCP et prépare l'état final."""
    traces = list(state.get("status_trace", []))
    final_ans = state.get("final_answer") or state.get("draft_answer") or MSG_NOT_FOUND

    if not state.get("is_blocked") and final_ans != MSG_SECURITY_ALERT:
        await mcp_tools["save_interaction"].ainvoke(
            {
                "session_id": state["session_id"],
                "user_msg": state["raw_question"],
                "assistant_msg": final_ans,
            }
        )
        traces.append("Mémoire conversationnelle mise à jour")

    return {"final_answer": final_ans, "status_trace": traces}
