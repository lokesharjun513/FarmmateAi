from app.modules.farmer.models import Farmer


def _completed_step(progress: int = 100) -> dict:
    return {
        "step": "completed",
        "title": "You're all set!",
        "message": "Let's start farming.",
        "progress": progress,
        "completed": True,
    }


def get_next_step(farmer: Farmer | None) -> dict:

    # User has not created a farmer profile yet
    if farmer is None:
        return {
            "step": "language",
            "title": "Welcome to FarmMate AI",
            "message": "Which language do you prefer?",
            "progress": 0,
            "completed": False,
        }

    # --------------------------------------------------------
    # The persisted onboarding flag is the authoritative source
    # of completion. profile_completion is progress information
    # only and must never claim completion on its own.
    # --------------------------------------------------------

    if getattr(farmer, "onboarding_completed", False):
        return _completed_step()

    # Profile started
    if farmer.profile_completion < 20:
        return {
            "step": "language",
            "title": "Welcome to FarmMate AI",
            "message": "Which language do you prefer?",
            "progress": farmer.profile_completion,
            "completed": False,
        }

    # Farm details
    if farmer.profile_completion < 100:
        return {
            "step": "farm",
            "title": "Let's add your first farm",
            "message": "Tell me about your farm.",
            "progress": farmer.profile_completion,
            "completed": False,
        }

    # --------------------------------------------------------
    # profile_completion reached 100 but onboarding was never
    # persisted as completed: an inconsistent legacy state.
    # Do not report it as completed.
    # --------------------------------------------------------

    return {
        "step": "profile",
        "title": "Almost there!",
        "message": "Review your profile to finish onboarding.",
        "progress": 100,
        "completed": False,
    }
