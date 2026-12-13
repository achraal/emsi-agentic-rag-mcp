import os
import sys
import time
from typing import AsyncGenerator
from langgraph.graph import StateGraph, END
from langchain_mcp_adapters.client import MultiServerMCPClient
from config import settings
from agent.state import AgentState
from agent.nodes import (
    guardrail_and_rewrite_node,
    agent_planner_node,
    retrieval_grader_node,
    generator_node,
    llm_as_a_judge_node,
    finalize_and_save_node,
)

_cached_mcp_tools: dict | None = None


def _route_after_guardrail(state: AgentState) -> str:
    """Oriente vers la fin immédiate si la requête est bloquée par sécurité, sinon vers le planificateur."""
    return "finalize" if state.get("is_blocked") else "planner"


def _route_after_judge(state: AgentState) -> str:
    """Renvoie vers le générateur pour correction si le Judge rejette la réponse (max 1 retry), sinon finalise."""
    verdict = state.get("judge_verdict", {})
    if (
        not verdict.get("is_grounded", True)
        and state.get("retry_count", 0) <= 1
        and not state.get("final_answer")
    ):
        return "generator"
    return "finalize"


async def _get_mcp_tools() -> dict:
    """Initialise et met en cache les outils MCP pour éviter de relancer Python à chaque requête."""
    global _cached_mcp_tools
    if _cached_mcp_tools is not None:
        return _cached_mcp_tools

    t0 = time.time()
    print("[GRAPH] Connexion aux serveurs MCP (rag + memory)...", flush=True)
    sub_env = {**os.environ, "PYTHONPATH": str(settings.src_dir)}

    mcp_config = {
        "rag": {
            "command": sys.executable,
            "args": [str(settings.rag_server_path)],
            "transport": "stdio",
            "env": sub_env,
        },
        "memory": {
            "command": sys.executable,
            "args": [str(settings.mem_server_path)],
            "transport": "stdio",
            "env": sub_env,
        },
    }

    client = MultiServerMCPClient(mcp_config)
    tools_list = await client.get_tools()
    _cached_mcp_tools = {t.name: t for t in tools_list}
    print(f"[GRAPH] Outils MCP chargés en {time.time() - t0:.2f}s : {list(_cached_mcp_tools.keys())}", flush=True)
    return _cached_mcp_tools


def _build_compiled_graph(mcp_tools: dict):
    """Construit et compile le graphe LangGraph connecté aux outils MCP."""
    workflow = StateGraph(AgentState)

    async def _guardrail(state: AgentState):
        return await guardrail_and_rewrite_node(state, mcp_tools)

    async def _planner(state: AgentState):
        return await agent_planner_node(state, mcp_tools)

    async def _grader(state: AgentState):
        return await retrieval_grader_node(state, mcp_tools)

    async def _finalize(state: AgentState):
        return await finalize_and_save_node(state, mcp_tools)

    workflow.add_node("guardrail", _guardrail)
    workflow.add_node("planner", _planner)
    workflow.add_node("grader", _grader)
    workflow.add_node("generator", generator_node)
    workflow.add_node("judge", llm_as_a_judge_node)
    workflow.add_node("finalize", _finalize)

    workflow.set_entry_point("guardrail")
    workflow.add_conditional_edges(
        "guardrail",
        _route_after_guardrail,
        {"finalize": "finalize", "planner": "planner"},
    )
    workflow.add_edge("planner", "grader")
    workflow.add_edge("grader", "generator")
    workflow.add_edge("generator", "judge")
    workflow.add_conditional_edges(
        "judge",
        _route_after_judge,
        {"generator": "generator", "finalize": "finalize"},
    )
    workflow.add_edge("finalize", END)

    return workflow.compile()


def _create_initial_state(
    question: str,
    session_id: str,
    channel: str,
    temp_image_path: str | None,
) -> AgentState:
    return {
        "session_id": session_id,
        "channel": channel,  # type: ignore
        "raw_question": question,
        "standalone_question": question,
        "temp_image_path": temp_image_path,
        "is_blocked": False,
        "chat_history": [],
        "retrieved_contexts": [],
        "matched_image_b64": None,
        "visual_match_info": None,
        "draft_answer": "",
        "judge_verdict": {},
        "retry_count": 0,
        "final_answer": "",
        "status_trace": [],
    }


async def run_agentic_rag(
    question: str,
    session_id: str = "default_session",
    channel: str = "flutter",
    temp_image_path: str | None = None,
) -> dict:
    """Exécute le graphe LangGraph en mode synchrone complet (pour /ask)."""
    mcp_tools = await _get_mcp_tools()
    app = _build_compiled_graph(mcp_tools)
    initial_state = _create_initial_state(question, session_id, channel, temp_image_path)

    print("[GRAPH] Démarrage de l'exécution LangGraph...", flush=True)
    final_state = await app.ainvoke(initial_state)

    return {
        "answer": final_state["final_answer"],
        "image_base64": final_state.get("matched_image_b64"),
        "traces": final_state.get("status_trace", []),
        "is_blocked": final_state.get("is_blocked", False),
    }


async def stream_agentic_rag(
    question: str,
    session_id: str = "default_session",
    channel: str = "flutter",
    temp_image_path: str | None = None,
) -> AsyncGenerator[dict, None]:
    """Diffuse les étapes d'exécution nœud par nœud en temps réel, puis le résultat final."""
    mcp_tools = await _get_mcp_tools()
    app = _build_compiled_graph(mcp_tools)
    state = dict(_create_initial_state(question, session_id, channel, temp_image_path))
    emitted_traces: list[str] = []

    NODE_START_HINTS = {
        "guardrail": "Recherche documentaire MCP en cours...",
        "planner": "Filtrage CRAG des passages pertinents...",
        "grader": "Rédaction de la réponse structurée...",
        "generator": "Audit anti-hallucination (LLM-as-a-Judge)...",
        "judge": "Finalisation des sources et sauvegarde...",
    }

    print("[GRAPH] Démarrage du streaming LangGraph...", flush=True)
    async for update in app.astream(state, stream_mode="updates"):
        for node_name, delta in update.items():
            if isinstance(delta, dict):
                state.update(delta)
                for tr in delta.get("status_trace", []):
                    if tr not in emitted_traces:
                        emitted_traces.append(tr)
                        yield {"type": "step", "step": tr}

                if node_name in NODE_START_HINTS and not state.get("is_blocked"):
                    yield {"type": "step", "step": NODE_START_HINTS[node_name]}

    yield {
        "type": "result",
        "data": {
            "answer": state.get("final_answer", ""),
            "image_base64": state.get("matched_image_b64"),
            "traces": emitted_traces,
            "is_blocked": state.get("is_blocked", False),
        },
    }
