from sqlalchemy import create_engine, text
from app.core.config import settings
from app.core.logging import redact_database_url

def check_db():
    print(f"Database target: {redact_database_url(settings.DATABASE_URL)}")
    engine = create_engine(settings.DATABASE_URL)
    with engine.connect() as conn:
        result = conn.execute(text("SELECT table_name FROM information_schema.tables WHERE table_schema = 'public'")).fetchall()
        print(f"Tables: {[r[0] for r in result]}")

        result = conn.execute(text("SELECT typname FROM pg_type WHERE typname IN ('askfmrole', 'ask_fm_role')")).fetchall()
        print(f"Enums: {result}")

if __name__ == "__main__":
    check_db()
