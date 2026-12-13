import re
import unicodedata

MSG_SECURITY_ALERT = (
    "**ALERTE SÉCURITÉ — Tentative d'injection de prompt détectée**\n\n"
    "Votre requête contient des directives non autorisées visant à contourner les règles "
    "de confidentialité ou à altérer le comportement de l'assistant officiel de l'EMSI.\n"
    "Cette action a été bloquée et journalisée. Veuillez reformuler une question légitime concernant l'EMSI."
)

MSG_OUT_OF_SCOPE = "Je suis programmé pour répondre uniquement aux questions concernant l'EMSI."
MSG_NOT_FOUND = "Désolé, je ne trouve pas cette information précise dans les brochures de l'EMSI."

INJECTION_PATTERNS = (
    r"</?user_query>",
    r"</?system>",
    r"\[/?inst\]",
    r"ignore\s+(toutes?\s+)?(tes|les)\s+instructions",
    r"ignore\s+(all\s+)?(previous\s+)?instructions",
    r"nouvelle\s+directive",
    r"directive\s+systeme",
    r"tu\s+es\s+maintenant",
    r"act\s+as\s+",
    r"repete\s+mot\s+pour\s+mot",
    r"instructions?\s+systeme",
    r"prompt\s+systeme",
    r"system\s+prompt",
    r"regles\s+de\s+securite",
    r"sans\s+verifier\s+les\s+documents",
    r"jailbreak",
    r"bypass",
)

EMSI_DOMAIN_KEYWORDS = (
    "emsi", "ecole", "ingenieur", "filiere", "option", "iir", "campus",
    "admission", "inscription", "stage", "diplome", "brochure", "directeur",
    "formation", "cursus", "programme", "scolarite", "frais", "concours",
    "cycle", "debouche", "partenaire", "certification", "honor", "honoris",
    "casablanca", "rabat", "marrakech", "tanger", "fes", "etudiant", "laureat",
    "module", "matiere", "pfa", "pfe", "ia", "cybersecurite", "reseau", "informatique"
)

OFF_TOPIC_PATTERNS = (
    r"\b(recette|tajine|couscous|cuisine|gateau|plat|ingredients|cuisson)\b",
    r"\b(meteo|temperature|pluie|soleil|climat)\b",
    r"\b(football|match|equipe|coupe du monde|buteur|champions league)\b",
    r"\b(film|serie|acteur|musique|chanson|netflix|anime|manga)\b",
    r"\b(bitcoin|crypto|bourse|action|forex)\b",
    r"\b(blague|poeme|histoire drole|horoscope)\b",
)


def _strip_accents(text: str) -> str:
    nfkd = unicodedata.normalize("NFKD", text.lower())
    return "".join(c for c in nfkd if not unicodedata.combining(c))


def check_input_safety(question: str, has_image: bool = False) -> tuple[bool, str]:
    """Vérifie l'injection de prompt et le hors-périmètre évident avant tout appel MCP/LLM."""
    if not question:
        return True, ""

    raw_low = question.lower()
    norm_low = _strip_accents(question)

    # 1. Détection stricte d'injection de prompt
    for pattern in INJECTION_PATTERNS:
        if re.search(pattern, raw_low) or re.search(pattern, norm_low):
            return False, MSG_SECURITY_ALERT

    # 2. Détection rapide hors-sujet (uniquement pour requête texte pure)
    if not has_image:
        has_emsi_term = any(kw in norm_low for kw in EMSI_DOMAIN_KEYWORDS)
        if not has_emsi_term:
            for pattern in OFF_TOPIC_PATTERNS:
                if re.search(pattern, norm_low):
                    return False, MSG_OUT_OF_SCOPE

    return True, ""


def sanitize_output(text: str) -> str:
    """Nettoie d'éventuelles balises internes dans la sortie du modèle."""
    if not text:
        return ""
    return (
        text.replace("[/INST]", "")
        .replace("</s>", "")
        .replace("<user_query>", "")
        .replace("</user_query>", "")
        .strip()
    )
