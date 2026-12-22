import pytest
from pydantic import ValidationError

from app.core.config import Settings
from app.core.migration_safety import MigrationSafetyError, parse_target
from tests.pg_test_support import validate_test_cluster


@pytest.mark.parametrize("option", ["host", "hostaddr", "port", "service", "dbname"])
def test_target_cannot_be_redirected_by_connection_options(option):
    url = f"postgresql://127.0.0.1:55433/postgres?{option}=other"
    with pytest.raises(ValueError, match="disposable"):
        validate_test_cluster(url)
    with pytest.raises(MigrationSafetyError, match="overrides"):
        parse_target(url, "test")
    with pytest.raises(ValidationError, match="override"):
        Settings(APP_ENV="testing", DATABASE_URL=url)


@pytest.mark.parametrize(
    "target",
    ["localhost:5432/postgres", "localhost:55433/farmate_test_db", "other.invalid:55433/postgres"],
)
def test_admin_fixtures_require_local_maintenance_database(target):
    with pytest.raises(ValueError, match="disposable"):
        validate_test_cluster(f"postgresql://{target}")
