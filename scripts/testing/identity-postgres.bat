@echo off
setlocal
if not defined TEST_PG_URL (
  echo TEST_PG_URL must be set to a disposable local PostgreSQL maintenance URL ^(127.0.0.1:55433, never farmate_test_db^).
  exit /b 1
)
pushd "%~dp0..\..\backend" || exit /b 1
set APP_ENV=testing
set DATABASE_URL=sqlite://
".venv\Scripts\python.exe" -m pytest app\modules\identity\tests\test_identity_postgres.py -v --no-header %*
set "result=%ERRORLEVEL%"
popd
exit /b %result%
