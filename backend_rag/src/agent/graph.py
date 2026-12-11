import os
import sys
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

def _route_after_guardrail(state: AgentState) -> str:
    """Oriente vers la fin immédiate si la requête est bloquée par sécurité, sinon vers le planificateur."""
    return "finalize" if state.get("is_blocked") else "planner"


def _route_after_judge(state: AgentState) -> str:
    """Renvoie vers le générateur pour correction si le Judge rejette la réponse (max 1 retry), sinon finalise."""
    verdict = state.get("judge_verdict", {})
    if not verdict.get("is_grounded", True) and state.get("retry_count", 0) <= 1 and not state.get("final_answer"):
        return "generator"
    return "finalize"


async def run_agentic_rag(
    question: str,
    session_id: str = "default_session",
    channel: str = "flutter",
    temp_image_path: str | None = None,
) -> dict:
    """
    Exécute le graphe LangGraph connecté aux serveurs MCP via stdio.
    """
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


    async with MultiServerMCPClient(mcp_config) as client:
        tools_list = await client.get_tools()
        mcp_tools = {t.name: t for t in tools_list}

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

        app = workflow.compile()

        initial_state: AgentState = {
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

        final_state = await app.ainvoke(initial_state)

        return {
            "answer": final_state["final_answer"],
            "image_base64": final_state.get("matched_image_b64"),
            "traces": final_state.get("status_trace", []),
        }
