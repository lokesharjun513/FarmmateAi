from uuid import uuid4

import pytest

from app.modules.farm.models import Farm
from app.modules.farm.schemas import (
    FarmCreateRequest,
    FarmUpdateRequest,
)
from app.modules.farm.service import (
    create_farm,
    delete_farm,
    get_deletion_preview,
    get_farm,
    list_farms,
    update_farm,
)
from app.shared.exceptions import (
    FarmDeletionConflictError,
    FarmNotFoundError,
)


# ============================================================
# TEST DATA
# ============================================================


def create_request(
    farm_name: str = "Test Farm",
    is_primary: bool = False,
) -> FarmCreateRequest:

    return FarmCreateRequest(
        farm_name=farm_name,
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Kavali",
        village="Example Village",
        latitude=14.9167,
        longitude=79.9944,
        land_area=2.5,
        land_unit="Acres",
        soil_type="Clay",
        water_source="Borewell",
        water_availability="HIGH",
        irrigation_method="Drip",
        is_primary=is_primary,
    )


# ============================================================
# FAKE REPOSITORY
# ============================================================


class FakeFarmRepository:

    def __init__(self):
        self.farms: list[Farm] = []
        self.created = False
        self.updated = False
        self.deleted = False
    # --------------------------------------------------------
    # CREATE
    # --------------------------------------------------------

    def create(
        self,
        farm: Farm,
    ) -> Farm:

        self.farms.append(farm)
        self.created = True

        return farm

    # --------------------------------------------------------
    # GET BY ID + FARMER
    # --------------------------------------------------------

    def get_by_id_and_farmer(
        self,
        farm_id,
        farmer_id,
    ) -> Farm | None:

        for farm in self.farms:

            if (
                farm.id == farm_id
                and farm.farmer_id == farmer_id
            ):
                return farm

        return None

    # --------------------------------------------------------
    # GET ALL
    # --------------------------------------------------------

    def get_all_by_farmer(
        self,
        farmer_id,
    ) -> list[Farm]:

        return [
            farm
            for farm in self.farms
            if farm.farmer_id == farmer_id
        ]

    # --------------------------------------------------------
    # UPDATE
    # --------------------------------------------------------

    def update(
        self,
        farm: Farm,
    ) -> Farm:

        self.updated = True

        return farm

    # --------------------------------------------------------
    # DELETE
    # --------------------------------------------------------

    def delete(
        self,
        farm: Farm,
    ) -> None:

        self.farms.remove(farm)
        self.deleted = True


# ============================================================
# CREATE FARM
# ============================================================


def test_create_farm():

    repository = FakeFarmRepository()

    farmer_id = uuid4()

    request = create_request(
        farm_name="My Farm",
    )

    result = create_farm(
        repository=repository,
        farmer_id=farmer_id,
        request=request,
    )

    assert result.farmer_id == farmer_id
    assert result.farm_name == "My Farm"
    assert result.state == "Andhra Pradesh"
    assert result.district == "Nellore"
    assert result.land_area == 2.5

    assert repository.created is True
    assert result in repository.farms


# ============================================================
# CREATE PRIMARY FARM
# ============================================================


def test_create_primary_farm():

    repository = FakeFarmRepository()

    farmer_id = uuid4()

    request = create_request(
        farm_name="Primary Farm",
        is_primary=True,
    )

    result = create_farm(
        repository=repository,
        farmer_id=farmer_id,
        request=request,
    )

    assert result.is_primary is True
    assert repository.created is True


# ============================================================
# GET FARM
# ============================================================


def test_get_farm():

    repository = FakeFarmRepository()

    farmer_id = uuid4()
    farm_id = uuid4()

    farm = Farm(
        id=farm_id,
        farmer_id=farmer_id,
        farm_name="Test Farm",
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Kavali",
        village="Example Village",
        land_area=2.0,
        land_unit="Acres",
    )

    repository.farms.append(farm)

    result = get_farm(
        repository=repository,
        farm_id=farm_id,
        farmer_id=farmer_id,
    )

    assert result is farm


# ============================================================
# GET FARM - NOT FOUND
# ============================================================


def test_get_farm_not_found():

    repository = FakeFarmRepository()

    with pytest.raises(FarmNotFoundError):

        get_farm(
            repository=repository,
            farm_id=uuid4(),
            farmer_id=uuid4(),
        )


# ============================================================
# FARM OWNERSHIP IS ENFORCED
# ============================================================


def test_get_farm_wrong_farmer():

    repository = FakeFarmRepository()

    real_farmer_id = uuid4()
    wrong_farmer_id = uuid4()
    farm_id = uuid4()

    farm = Farm(
        id=farm_id,
        farmer_id=real_farmer_id,
        farm_name="Private Farm",
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Kavali",
        village="Example Village",
        land_area=2.0,
        land_unit="Acres",
    )

    repository.farms.append(farm)

    with pytest.raises(FarmNotFoundError):

        get_farm(
            repository=repository,
            farm_id=farm_id,
            farmer_id=wrong_farmer_id,
        )


# ============================================================
# LIST FARMS
# ============================================================


def test_list_farms():

    repository = FakeFarmRepository()

    farmer_id = uuid4()

    farm_one = Farm(
        id=uuid4(),
        farmer_id=farmer_id,
        farm_name="Farm One",
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Kavali",
        village="Village One",
        land_area=2.0,
        land_unit="Acres",
    )

    farm_two = Farm(
        id=uuid4(),
        farmer_id=farmer_id,
        farm_name="Farm Two",
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Kavali",
        village="Village Two",
        land_area=3.0,
        land_unit="Acres",
    )

    repository.farms.extend(
        [
            farm_one,
            farm_two,
        ]
    )

    result = list_farms(
        repository=repository,
        farmer_id=farmer_id,
    )

    assert len(result) == 2
    assert farm_one in result
    assert farm_two in result


# ============================================================
# LIST FARMS ISOLATION
# ============================================================


def test_list_farms_only_returns_farmer_farms():

    repository = FakeFarmRepository()

    farmer_one = uuid4()
    farmer_two = uuid4()

    farm_one = Farm(
        id=uuid4(),
        farmer_id=farmer_one,
        farm_name="Farmer One Farm",
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Kavali",
        village="Village One",
        land_area=2.0,
        land_unit="Acres",
    )

    farm_two = Farm(
        id=uuid4(),
        farmer_id=farmer_two,
        farm_name="Farmer Two Farm",
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Kavali",
        village="Village Two",
        land_area=3.0,
        land_unit="Acres",
    )

    repository.farms.extend(
        [
            farm_one,
            farm_two,
        ]
    )

    result = list_farms(
        repository=repository,
        farmer_id=farmer_one,
    )

    assert len(result) == 1
    assert result[0] is farm_one


# ============================================================
# UPDATE FARM
# ============================================================


def test_update_farm():

    repository = FakeFarmRepository()

    farmer_id = uuid4()
    farm_id = uuid4()

    farm = Farm(
        id=farm_id,
        farmer_id=farmer_id,
        farm_name="Old Farm Name",
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Kavali",
        village="Example Village",
        land_area=2.0,
        land_unit="Acres",
    )

    request = FarmUpdateRequest(
        farm_name="Updated Farm",
        land_area=5.0,
    )

    result = update_farm(
        repository=repository,
        farm=farm,
        request=request,
    )

    assert result is farm
    assert result.farm_name == "Updated Farm"
    assert result.land_area == 5.0

    assert repository.updated is True


# ============================================================
# UPDATE ONLY SUPPLIED FIELDS
# ============================================================


def test_update_farm_only_changes_supplied_fields():

    repository = FakeFarmRepository()

    farmer_id = uuid4()

    farm = Farm(
        id=uuid4(),
        farmer_id=farmer_id,
        farm_name="Original Farm",
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Kavali",
        village="Example Village",
        land_area=2.0,
        land_unit="Acres",
    )

    request = FarmUpdateRequest(
        farm_name="New Farm Name",
    )

    update_farm(
        repository=repository,
        farm=farm,
        request=request,
    )

    assert farm.farm_name == "New Farm Name"
    assert farm.land_area == 2.0
    assert farm.state == "Andhra Pradesh"


# ============================================================
# UPDATE NULLABLE FIELDS
# ============================================================


def test_update_farm_can_clear_nullable_fields():

    repository = FakeFarmRepository()

    farm = Farm(
        id=uuid4(),
        farmer_id=uuid4(),
        farm_name="Test Farm",
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Kavali",
        village="Example Village",
        land_area=2.0,
        land_unit="Acres",
        soil_type="Clay",
        water_source="Borewell",
    )

    request = FarmUpdateRequest(
        soil_type=None,
        water_source=None,
    )

    update_farm(
        repository=repository,
        farm=farm,
        request=request,
    )

    assert farm.soil_type is None
    assert farm.water_source is None


# ============================================================
# DELETE FARM
# ============================================================


def test_delete_farm():

    repository = FakeFarmRepository()

    farm = Farm(
        id=uuid4(),
        farmer_id=uuid4(),
        farm_name="Delete Me",
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Kavali",
        village="Example Village",
        land_area=2.0,
        land_unit="Acres",
    )

    repository.farms.append(farm)

    delete_farm(
        repository=repository,
        farm=farm,
    )

    assert repository.deleted is True
    assert farm not in repository.farms


# ============================================================
# CREATE FARM - TIMEZONE AUTO-RESOLUTION
# ============================================================


def test_create_farm_resolves_timezone_from_coordinates():

    repository = FakeFarmRepository()
    farmer_id = uuid4()

    request = create_request(
        farm_name="Timezone Farm",
    )

    # create_request() uses latitude=14.9167, longitude=79.9944
    # (Kavali, Andhra Pradesh) -> Asia/Kolkata
    result = create_farm(
        repository=repository,
        farmer_id=farmer_id,
        request=request,
    )

    assert result.timezone == "Asia/Kolkata"


def test_create_farm_without_coordinates_has_no_timezone():

    repository = FakeFarmRepository()
    farmer_id = uuid4()

    request = FarmCreateRequest(
        farm_name="No Coords Farm",
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Kavali",
        village="Example Village",
        latitude=None,
        longitude=None,
        land_area=2.5,
        land_unit="Acres",
    )

    result = create_farm(
        repository=repository,
        farmer_id=farmer_id,
        request=request,
    )

    assert result.timezone is None


# ============================================================
# UPDATE FARM - TIMEZONE RECALCULATION
# ============================================================


def test_update_farm_recalculates_timezone_when_coordinates_change():

    repository = FakeFarmRepository()

    farm = Farm(
        id=uuid4(),
        farmer_id=uuid4(),
        farm_name="Test Farm",
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Kavali",
        village="Example Village",
        land_area=2.0,
        land_unit="Acres",
        latitude=14.9167,
        longitude=79.9944,
        timezone="Asia/Kolkata",
    )

    repository.farms.append(farm)

    request = FarmUpdateRequest(
        latitude=40.7128,  # NYC
        longitude=-74.0060,
    )

    result = update_farm(
        repository=repository,
        farm=farm,
        request=request,
    )

    assert result.timezone == "America/New_York"


def test_update_farm_clears_timezone_when_coordinates_removed():

    repository = FakeFarmRepository()

    farm = Farm(
        id=uuid4(),
        farmer_id=uuid4(),
        farm_name="Test Farm",
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Kavali",
        village="Example Village",
        land_area=2.0,
        land_unit="Acres",
        latitude=14.9167,
        longitude=79.9944,
        timezone="Asia/Kolkata",
    )

    repository.farms.append(farm)

    request = FarmUpdateRequest(
        latitude=None,
        longitude=None,
    )

    result = update_farm(
        repository=repository,
        farm=farm,
        request=request,
    )

    assert result.timezone is None


def test_update_farm_preserves_timezone_when_coordinates_unchanged():

    repository = FakeFarmRepository()

    farm = Farm(
        id=uuid4(),
        farmer_id=uuid4(),
        farm_name="Test Farm",
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Kavali",
        village="Example Village",
        land_area=2.0,
        land_unit="Acres",
        latitude=14.9167,
        longitude=79.9944,
        timezone="Asia/Kolkata",
    )

    repository.farms.append(farm)

    request = FarmUpdateRequest(
        farm_name="Renamed Farm",
    )

    result = update_farm(
        repository=repository,
        farm=farm,
        request=request,
    )

    assert result.farm_name == "Renamed Farm"
    assert result.timezone == "Asia/Kolkata"


def test_update_farm_cannot_accept_client_supplied_timezone():

    # The client literally cannot supply a timezone: neither create nor
    # update schema exposes the field. Server-side resolution is the only
    # writer of farm.timezone (enforced in update_farm by skipping the
    # field entirely).
    assert "timezone" not in FarmUpdateRequest.model_fields
    assert "timezone" not in FarmCreateRequest.model_fields


# ============================================================
# DELETION COORDINATION
# ============================================================


class _FakeDb:
    """Minimal session stub: no advisory locks on this bind, controlled
    scalar() answers for the blocker queries."""

    def __init__(self, scalars):
        self._scalars = list(scalars)
        self.calls = 0

    def get_bind(self):
        return None

    def scalar(self, statement):
        self.calls += 1
        if self._scalars:
            return self._scalars.pop(0)
        return None


class CoordinatedFakeFarmRepository(FakeFarmRepository):

    def __init__(self, scalars):
        super().__init__()
        self.db = _FakeDb(scalars)
        self.locked = False

    def get_by_id_and_farmer_for_update(self, farm_id, farmer_id):
        self.locked = True
        return self.get_by_id_and_farmer(farm_id, farmer_id)


def _coordinated_farm():
    return Farm(
        id=uuid4(),
        farmer_id=uuid4(),
        farm_name="Coordinated Farm",
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Kavali",
        village="Example Village",
        land_area=2.0,
        land_unit="Acres",
    )


def test_delete_farm_blocks_when_scheduled_job_is_running():

    farm = _coordinated_farm()

    repository = CoordinatedFakeFarmRepository(
        scalars=["running-execution-id", None],
    )
    repository.farms.append(farm)

    with pytest.raises(FarmDeletionConflictError) as exc_info:

        delete_farm(repository=repository, farm=farm)

    assert "scheduled job" in str(exc_info.value).lower()
    assert repository.locked is True
    assert repository.deleted is False


def test_delete_farm_blocks_when_outbox_lease_is_active():

    farm = _coordinated_farm()

    repository = CoordinatedFakeFarmRepository(
        scalars=[None, "processing-outbox-id"],
    )
    repository.farms.append(farm)

    with pytest.raises(FarmDeletionConflictError) as exc_info:

        delete_farm(repository=repository, farm=farm)

    assert "notification" in str(exc_info.value).lower()
    assert repository.deleted is False


def test_delete_farm_proceeds_when_no_work_is_active():

    farm = _coordinated_farm()

    repository = CoordinatedFakeFarmRepository(scalars=[None, None])
    repository.farms.append(farm)

    delete_farm(repository=repository, farm=farm)

    assert repository.locked is True
    assert repository.deleted is True


def test_delete_farm_missing_after_lock_raises_not_found():

    farm = _coordinated_farm()

    repository = CoordinatedFakeFarmRepository(scalars=[])

    with pytest.raises(FarmNotFoundError):

        delete_farm(repository=repository, farm=farm)

    assert repository.deleted is False


# ============================================================
# DELETION PREVIEW
# ============================================================


def test_deletion_preview_includes_farm_owned_counts():

    farm = _coordinated_farm()

    class PreviewRepository(FakeFarmRepository):

        def get_deletion_preview(self, farm):
            return {
                "crop_seasons": 2,
                "activities": 7,
                "crop_stages": 3,
                "scheduled_jobs": 3,
                "scheduled_job_executions": 9,
                "notification_outbox": 4,
            }

    preview = get_deletion_preview(
        repository=PreviewRepository(),
        farm=farm,
    )

    assert preview.farm_id == farm.id
    assert preview.farm_name == "Coordinated Farm"
    assert preview.crop_seasons == 2
    assert preview.activities == 7
    assert preview.crop_stages == 3
    assert preview.scheduled_jobs == 3
    assert preview.scheduled_job_executions == 9
    assert preview.notification_outbox == 4