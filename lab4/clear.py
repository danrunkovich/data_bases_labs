import psycopg2

DB_CONFIG = {
    "dbname": "pickup_network",
    "user": "db_user",
    "password": "1234",
    "host": "localhost",
    "port": 5432
}


def clear_database():
    try:
        conn = psycopg2.connect(**DB_CONFIG)
        cur = conn.cursor()

        # Динамическая очистка всех таблиц со сбросом счетчиков
        cur.execute("""
            DO $$ 
            DECLARE 
                r RECORD;
            BEGIN
                FOR r IN (SELECT tablename FROM pg_tables WHERE schemaname = 'public') 
                LOOP
                    EXECUTE 'TRUNCATE TABLE ' || quote_ident(r.tablename) || ' RESTART IDENTITY CASCADE;';
                END LOOP;
            END $$;
        """)

        conn.commit()
        print(" Все таблицы успешно очищены! Счетчики ID сброшены на 1.")

    except Exception as e:
        if conn:
            conn.rollback()
        print(f" Ошибка при очистке: {e}")
    finally:
        if cur:
            cur.close()
        if conn:
            conn.close()


if __name__ == "__main__":
    clear_database()