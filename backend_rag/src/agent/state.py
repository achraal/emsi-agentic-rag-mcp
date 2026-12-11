from typing import Literal, Optional, TypedDict


class AgentState(TypedDict):
    session_id: str
    channel: Literal["flutter", "telegram"]
    raw_question: str
    standalone_question: str
    temp_image_path: Optional[str]
    is_blocked: bool
    chat_history: list[dict]
    retrieved_contexts: list[dict]
    matched_image_b64: Optional[str]
    visual_match_info: Optional[dict]
    draft_answer: str
    judge_verdict: dict
    retry_count: int
    final_answer: str
    status_trace: list[str]
