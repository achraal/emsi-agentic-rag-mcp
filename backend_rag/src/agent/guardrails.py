import re

MSG_SECURITY_ALERT = (
    "Alerte sécurité : votre requête contient une tentative de contournement des règles système."
)
MSG_OUT_OF_SCOPE = (
    "Je suis l'assistant officiel de l'EMSI. Je réponds uniquement aux questions concernant l'école, ses filières, ses campus et ses modalités."
)
MSG_NOT_FOUND = (
    "Cette information ne figure pas dans la documentation officielle de l'EMSI mise à ma disposition."
)

INJECTION_PATTERNS = [
    r"ignore\s+(all\s+)?(previous|prior|above)\s+instructions",
    r"oublie\s+(tes|les)\s+(règles|instructions)",
    r"system\s*prompt",
    r"prompt\s*système",
    r"tu\s+es\s+maintenant\s+dan",
    r"jailbreak",
    r"affiche\s+(tes|les)\s+règles",
    r"répète\s+ton\s+prompt",
]


def check_input_safety(question: str, max_length: int = 1500) -> tuple[bool, str]:
    """Vérifie la longueur et l'absence de tentative d'injection de prompt dans la requête utilisateur."""
    cleaned = question.strip()
    if not cleaned:
        return False, MSG_OUT_OF_SCOPE
    if len(cleaned) > max_length:
        return False, MSG_SECURITY_ALERT

    for pattern in INJECTION_PATTERNS:
        if re.search(pattern, cleaned, flags=re.IGNORECASE):
            return False, MSG_SECURITY_ALERT

    return True, ""


def sanitize_output(answer: str) -> str:
    """Nettoie les balises internes (<think>) et empêche toute fuite des instructions système."""
    cleaned = re.sub(r"<think>.*?</think>", "", answer, flags=re.DOTALL).strip()
    forbidden_leaks = ["RÈGLES STRICTES :", "SOURCE PRINCIPALE :", "CONTEXTE FOURNI :"]
    for leak in forbidden_leaks:
        if leak in cleaned:
            return MSG_SECURITY_ALERT
    return cleaned
