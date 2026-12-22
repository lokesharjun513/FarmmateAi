from uuid import UUID

from sqlalchemy.exc import IntegrityError

from app.modules.farmer.models import Farmer
from app.modules.farmer.repository import FarmerRepository
from app.modules.farmer.schemas import (
    FarmerCreateRequest,
    FarmerUpdateRequest,
)
from app.shared.constants import PROFILE_COMPLETE, PROFILE_INITIAL
from app.shared.exceptions import (
    FarmerProfileAlreadyExistsError,
    FarmerProfileNotFoundError,
)


def _mark_onboarding_completed(farmer: Farmer) -> None:
    """Persist the authoritative onboarding-completion state.

    Idempotent: applying it to an already-completed profile keeps the
    same values.
    """

    farmer.onboarding_completed = True
    farmer.profile_completion = PROFILE_COMPLETE


# ============================================================
# CREATE FARMER PROFILE
# ============================================================


def create_farmer_profile(
    repository: FarmerRepository,
    user_id: UUID,
    request: FarmerCreateRequest,
) -> Farmer:
    """
    Create a farmer profile for an authenticated user.

    A user can have only one farmer profile.
    """

    # --------------------------------------------------------
    # Prevent duplicate farmer profiles.
    # --------------------------------------------------------

    existing_farmer = repository.get_by_user_id(
        user_id,
    )

    if existing_farmer:
        raise FarmerProfileAlreadyExistsError()

    # --------------------------------------------------------
    # Create farmer profile.
    #
    # Onboarding completion is set atomically with the insert when the
    # onboarding flow requests it, so a lost response or an app close
    # cannot leave a saved profile with an unpersisted completion.
    # --------------------------------------------------------

    onboarding_completed = bool(request.complete_onboarding)

    farmer = Farmer(
        user_id=user_id,
        preferred_language=request.preferred_language,
        experience_years=request.experience_years,
        profile_completion=(
            PROFILE_COMPLETE if onboarding_completed else PROFILE_INITIAL
        ),
        onboarding_completed=onboarding_completed,
    )

    try:
        return repository.create(farmer)
    except IntegrityError:
        # Concurrent creation for the same user: the unique constraint
        # on farmers.user_id is the final duplicate guard. The
        # repository has already rolled back the failed transaction.
        raise FarmerProfileAlreadyExistsError()


# ============================================================
# GET FARMER PROFILE
# ============================================================


def get_farmer_profile(
    repository: FarmerRepository,
    user_id: UUID,
) -> Farmer:
    """
    Get the farmer profile belonging to the authenticated user.
    """

    farmer = repository.get_by_user_id(
        user_id,
    )

    if farmer is None:
        raise FarmerProfileNotFoundError()

    return farmer


# ============================================================
# UPDATE FARMER PROFILE
# ============================================================


def update_farmer_profile(
    repository: FarmerRepository,
    user_id: UUID,
    request: FarmerUpdateRequest,
) -> Farmer:
    """
    Update the farmer profile belonging to the authenticated user.

    Only fields explicitly supplied by the client are updated.
    """

    farmer = repository.get_by_user_id(
        user_id,
    )

    if farmer is None:
        raise FarmerProfileNotFoundError()

    # --------------------------------------------------------
    # Get only fields explicitly supplied by the client.
    #
    # This allows:
    #
    # {}                         → change nothing
    # {"preferred_language": ...} → update language
    # {"experience_years": 5}     → update experience
    # {"experience_years": null}  → clear experience
    #
    # complete_onboarding is an instruction, not a farmer column,
    # so it is removed before applying the remaining fields.
    # --------------------------------------------------------

    update_data = request.model_dump(
        exclude_unset=True,
    )

    complete_onboarding = bool(
        update_data.pop(
            "complete_onboarding",
            False,
        )
    )

    for field, value in update_data.items():
        setattr(
            farmer,
            field,
            value,
        )

    # --------------------------------------------------------
    # Onboarding completion
    #
    # Persisted by the backend only. Repeated submissions are
    # idempotent and return the same completed profile.
    # --------------------------------------------------------

    if complete_onboarding:
        _mark_onboarding_completed(farmer)

    return repository.update(
        farmer,
    )
