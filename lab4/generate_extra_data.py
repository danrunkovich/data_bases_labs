import psycopg2
from datetime import datetime, timedelta
import random

DB_CONFIG = {
    "dbname": "pickup_network",
    "user": "db_user",
    "password": "1234",  # Ваш пароль
    "host": "localhost",
    "port": 5432
}

def generate_extra_data():
    conn = None
    cur = None
    try:
        conn = psycopg2.connect(**DB_CONFIG)
        cur = conn.cursor()
        print(" Успешное подключение к PostgreSQL!")

        # Уникальный префикс по текущему времени, чтобы не пересекаться со старыми записями
        seed = int(datetime.now().timestamp()) % 1000000

        # =====================================================================
        # 1. E1. Партнеры (12 записей) с защитой от дубликатов по email
        # =====================================================================
        partner_companies = [
            "Яндекс Маркет Северо-Запад", "Wildberries Центр", "СберМегаМаркет Ритейл",
            "DNS Электроника", "М.Видео Дистрибуция", "Ситилинк Логистик",
            "Lamoda Одежда", "Ozon Express", "AliExpress Россия", "ВсеИнструменты Склад",
            "Детский Мир Поставки", "Спортмастер Доставка"
        ]
        partner_ids = []
        for i, name in enumerate(partner_companies):
            phone = f"+7910{random.randint(1000000, 9999999)}"
            email = f"corp_{seed}_{i}@market.fake"
            status = random.choice(['активен', 'активен', 'неактивен'])
            cur.execute("""
                INSERT INTO partner (org_name, phone, email, status)
                VALUES (%s, %s, %s, %s)
                ON CONFLICT (email) DO NOTHING
                RETURNING partner_id;
            """, (f"{name} #{seed % 1000 + i}", phone, email, status))
            res = cur.fetchone()
            if res:
                partner_ids.append(res[0])
            else:
                cur.execute("SELECT partner_id FROM partner WHERE email = %s;", (email,))
                partner_ids.append(cur.fetchone()[0])
        print(f" [1/17] partner: готово ({len(partner_ids)} записей)")

        # =====================================================================
        # 2. E3. Пункты выдачи (12 записей) с защитой от дубликатов по адресу
        # =====================================================================
        streets = [
            "ул. Арбат", "пр-кт Ленинский", "ул. Бауманская", "ул. Профсоюзная",
            "Шоссе Энтузиастов", "ул. Новый Арбат", "Кутузовский пр-кт", "ул. Сущевский Вал",
            "пр-кт Вернадского", "ул. Люблинская", "ул. Первомайская", "Дмитровское шоссе"
        ]
        point_ids = []
        for i, street in enumerate(streets):
            addr = f"г. Москва, {street}, д. {seed % 200 + i}, пом. {i+1}"
            status = random.choice(['работает', 'работает', 'на техническом осмотре'])
            cur.execute("""
                INSERT INTO pickup_point (address, status)
                VALUES (%s, %s)
                ON CONFLICT (address) DO NOTHING
                RETURNING point_id;
            """, (addr, status))
            res = cur.fetchone()
            if res:
                point_ids.append(res[0])
            else:
                cur.execute("SELECT point_id FROM pickup_point WHERE address = %s;", (addr,))
                point_ids.append(cur.fetchone()[0])
        print(f" [2/17] pickup_point: готово ({len(point_ids)} записей)")

        # =====================================================================
        # 3. E7. Реестры передачи (15 записей)
        # =====================================================================
        registry_ids = []
        for i in range(15):
            past_time = datetime.now() - timedelta(days=random.randint(1, 20), hours=random.randint(1, 23))
            cur.execute("""
                INSERT INTO transfer_registry (created_at)
                VALUES (%s)
                RETURNING registry_id;
            """, (past_time,))
            registry_ids.append(cur.fetchone()[0])
        print(f" [3/17] transfer_registry: готово ({len(registry_ids)} записей)")

        # =====================================================================
        # 4. E17. Клиенты (14 записей)
        # =====================================================================
        clients_data = [
            ("Соколов Дмитрий Андреевич", 28), ("Кузнецова Ольга Павловна", 31),
            ("Попов Максим Сергеевич", 19), ("Васильева Елена Игоревна", 45),
            ("Новиков Артем Денисович", 23), ("Морозова Татьяна Владимировна", 38),
            ("Федоров Михаил Романович", 52), ("Волкова Анна Кирилловна", 21),
            ("Алексеев Илья Олегович", 35), ("Лебедева Дарья Дмитриевна", 27),
            ("Семенов Егор Антонович", 16), ("Павлова Екатерина Львовна", 41),
            ("Козлов Никита Вадимович", 29), ("Степанова Марина Юрьевна", 33)
        ]
        client_ids = []
        for i, (name, age) in enumerate(clients_data):
            phone = f"+7925{random.randint(1000000, 9999999)}"
            email = f"client_{seed}_{i}@post.fake"
            status = 'активен' if random.random() > 0.1 else 'заблокирован'
            cur.execute("""
                INSERT INTO client (phone, email, full_name, age, status)
                VALUES (%s, %s, %s, %s, %s)
                RETURNING client_id;
            """, (phone, email, name, age, status))
            client_ids.append(cur.fetchone()[0])
        print(f" [4/17] client: готово ({len(client_ids)} записей)")

        # =====================================================================
        # 5. E2. Договоры партнеров (14 записей)
        # =====================================================================
        contract_ids = []
        for i in range(14):
            pid = partner_ids[i % len(partner_ids)]
            s_date = datetime.now().date() - timedelta(days=random.randint(30, 150))
            e_date = s_date + timedelta(days=random.randint(180, 365))
            status = random.choice(['действует', 'действует', 'истек срок действия'])
            cur.execute("""
                INSERT INTO partner_contract (partner_id, start_date, end_date, status)
                VALUES (%s, %s, %s, %s)
                RETURNING contract_id;
            """, (pid, s_date, e_date, status))
            contract_ids.append(cur.fetchone()[0])
        print(f" [5/17] partner_contract: готово ({len(contract_ids)} записей)")

        # =====================================================================
        # 6. E4. Места хранения (ячейки) (15 записей)
        # =====================================================================
        storage_places = []
        for i in range(15):
            pt_id = point_ids[i % len(point_ids)]
            place_num = 500 + (seed % 1000) + i
            # Длина, ширина, высота строго < 2.0 (по условию CHECK)
            l = round(random.uniform(0.300, 1.800), 3)
            w = round(random.uniform(0.300, 1.800), 3)
            h = round(random.uniform(0.200, 1.500), 3)
            status = random.choice(['свободно', 'занято', 'свободно'])
            cur.execute("""
                INSERT INTO storage_place (point_id, place_id, length_m, width_m, height_m, status)
                VALUES (%s, %s, %s, %s, %s, %s)
                ON CONFLICT (point_id, place_id) DO NOTHING;
            """, (pt_id, place_num, l, w, h, status))
            storage_places.append((pt_id, place_num))
        print(f" [6/17] storage_place: готово ({len(storage_places)} записей)")

        # =====================================================================
        # 7. E8. Курьерские рейсы (13 записей)
        # =====================================================================
        trip_ids = []
        for i in range(13):
            reg_id = registry_ids[i % len(registry_ids)]
            snd = point_ids[i % len(point_ids)]
            rcv = point_ids[(i + 1) % len(point_ids)]
            dep = datetime.now() - timedelta(days=random.randint(1, 15), hours=random.randint(4, 10))
            arr = dep + timedelta(hours=random.randint(2, 5))
            status = random.choice(['завершен', 'в процессе отправки', 'запланирован'])
            cur.execute("""
                INSERT INTO courier_trip (registry_id, sender_point_id, receiver_point_id, status, departure_time, arrival_time)
                VALUES (%s, %s, %s, %s, %s, %s)
                RETURNING trip_id;
            """, (reg_id, snd, rcv, status, dep, arr))
            trip_ids.append(cur.fetchone()[0])
        print(f" [7/17] courier_trip: готово ({len(trip_ids)} записей)")

        # =====================================================================
        # 8. E9. Операции приема (14 записей)
        # =====================================================================
        rec_op_ids = []
        for i in range(14):
            reg_id = registry_ids[i % len(registry_ids)]
            st = datetime.now() - timedelta(days=random.randint(1, 10), hours=random.randint(2, 6))
            et = st + timedelta(minutes=random.randint(20, 60))
            status = random.choice(['проведена', 'проведена', 'в процессе выполнения'])
            cur.execute("""
                INSERT INTO receiving_operation (registry_id, start_time, end_time, status)
                VALUES (%s, %s, %s, %s)
                RETURNING receiving_op_id;
            """, (reg_id, st, et, status))
            rec_op_ids.append(cur.fetchone()[0])
        print(f" [8/17] receiving_operation: готово ({len(rec_op_ids)} записей)")

        # =====================================================================
        # 9. E16. Начисления партнерам (14 записей)
        # =====================================================================
        payout_ids = []
        for i in range(14):
            cid = contract_ids[i % len(contract_ids)]
            reg_id = registry_ids[i % len(registry_ids)]
            amt = round(random.uniform(2500.0, 95000.0), 2)
            ptime = datetime.now() - timedelta(days=random.randint(1, 15))
            status = random.choice(['начислено', 'запланировано'])
            cur.execute("""
                INSERT INTO partner_payout (contract_id, registry_id, amount_rub, processed_at, status)
                VALUES (%s, %s, %s, %s, %s)
                RETURNING payout_id;
            """, (cid, reg_id, amt, ptime, status))
            payout_ids.append(cur.fetchone()[0])
        print(f" [9/17] partner_payout: готово ({len(payout_ids)} записей)")

        # =====================================================================
        # 10. E5. Отправления (15 записей)
        # =====================================================================
        departures = []
        for i in range(15):
            pid = partner_ids[i % len(partner_ids)]
            dep_id = 8000 + (seed % 1000) + i
            reg_id = registry_ids[i % len(registry_ids)]
            status = random.choice(['полностью доставлено', 'частично доставлено', 'не доставлено'])
            end_d = datetime.now().date() + timedelta(days=random.randint(5, 20))
            cur.execute("""
                INSERT INTO departure (partner_id, departure_id, registry_id, status, storage_end_date)
                VALUES (%s, %s, %s, %s, %s)
                ON CONFLICT (partner_id, departure_id) DO NOTHING;
            """, (pid, dep_id, reg_id, status, end_d))
            departures.append((pid, dep_id))
        print(f" [10/17] departure: готово ({len(departures)} записей)")

        # =====================================================================
        # 11. E10. Размещения (14 записей)
        # =====================================================================
        for i in range(14):
            pt_id, pl_id = storage_places[i % len(storage_places)]
            rop_id = rec_op_ids[i % len(rec_op_ids)]
            st = datetime.now() - timedelta(days=random.randint(1, 5), hours=random.randint(1, 4))
            status = random.choice(['проведено', 'в процессе'])
            cur.execute("""
                INSERT INTO placement (point_id, place_id, receiving_op_id, start_time, status)
                VALUES (%s, %s, %s, %s, %s);
            """, (pt_id, pl_id, rop_id, st, status))
        print(f" [11/17] placement: готово (14 записей)")

        # =====================================================================
        # 12. E15. Акты расхождения (12 записей)
        # СТРОГО: status IN ('в силе', 'расторжен')
        # =====================================================================
        for i in range(12):
            rop_id = rec_op_ids[i % len(rec_op_ids)]
            c_time = datetime.now() - timedelta(days=random.randint(1, 8))
            status = random.choice(['в силе', 'в силе', 'расторжен'])
            cur.execute("""
                INSERT INTO collision_act (receiving_op_id, created_at, status)
                VALUES (%s, %s, %s);
            """, (rop_id, c_time, status))
        print(f" [12/17] collision_act: готово (12 записей)")

        # =====================================================================
        # 13. E11. Уведомления (14 записей)
        # =====================================================================
        messages = [
            "Ваш заказ готов к выдаче!", "Срок бесплатного хранения заканчивается через 2 дня.",
            "Поступило отправление в пункт выдачи.", "Код получения отправлен в SMS.",
            "Напоминание о получении посылки."
        ]
        for i in range(14):
            clid = client_ids[i % len(client_ids)]
            rop_id = rec_op_ids[i % len(rec_op_ids)]
            txt = messages[i % len(messages)]
            s_time = datetime.now() - timedelta(days=random.randint(1, 6), hours=random.randint(1, 8))
            cur.execute("""
                INSERT INTO notification (client_id, receiving_op_id, message_text, sent_at)
                VALUES (%s, %s, %s, %s);
            """, (clid, rop_id, txt, s_time))
        print(f" [13/17] notification: готово (14 записей)")

        # =====================================================================
        # 14. E6. Грузовые места (18 записей)
        # =====================================================================
        cargo_items = [
            "Пылесос беспроводной", "Кофеварка рожковая", "Наушники беспроводные",
            "Фитнес-трекер", "Набор посуды", "Кроссовки зимние", "Куртка мембранная",
            "Портативная колонка", "Внешний аккумулятор", "Электрическая зубная щетка",
            "Клавиатура механическая", "Игровая мышь", "Монитор 24 дюйма", "Увлажнитель воздуха",
            "Фен профессиональный", "Набор отверток", "Термос стальной", "Чайник электрический"
        ]
        cargo_place_ids = []
        for i in range(18):
            pid, did = departures[i % len(departures)]
            desc = cargo_items[i % len(cargo_items)]
            w_kg = round(random.uniform(0.250, 18.500), 3)  # Влезает в NUMERIC(5,3)
            l = round(random.uniform(0.100, 1.500), 3)       # Строго < 2.0
            w = round(random.uniform(0.100, 1.200), 3)       # Строго < 2.0
            h = round(random.uniform(0.050, 1.100), 3)       # Строго < 2.0
            min_a = 18 if "отверток" in desc else 14
            cur.execute("""
                INSERT INTO cargo_place (partner_id, departure_id, min_age, weight_kg, length_m, width_m, height_m, description)
                VALUES (%s, %s, %s, %s, %s, %s, %s, %s)
                RETURNING cargo_place_id;
            """, (pid, did, min_a, w_kg, l, w, h, desc))
            cargo_place_ids.append(cur.fetchone()[0])
        print(f" [14/17] cargo_place: готово ({len(cargo_place_ids)} записей)")

        # =====================================================================
        # 15. E13. Продление хранения (12 записей)
        # =====================================================================
        reasons = [
            "Задержка в командировке", "Обращение в службу поддержки", "Болезнь получателя",
            "Продление через мобильное приложение", "Согласовано с оператором ПВЗ"
        ]
        for i in range(12):
            pid, did = departures[i % len(departures)]
            old_d = datetime.now().date() + timedelta(days=random.randint(1, 4))
            new_d = old_d + timedelta(days=random.randint(7, 10))
            rsn = reasons[i % len(reasons)]
            cur.execute("""
                INSERT INTO storage_extension (partner_id, departure_id, old_end_date, new_end_date, reason)
                VALUES (%s, %s, %s, %s, %s);
            """, (pid, did, old_d, new_d, rsn))
        print(f" [15/17] storage_extension: готово (12 записей)")

        # =====================================================================
        # 16. E12. Выдача (10 записей)
        # cargo_place_id — PRIMARY KEY, берем строго новые уникальные id
        # =====================================================================
        issued_places = cargo_place_ids[:10]
        for i, cpid in enumerate(issued_places):
            clid = client_ids[i % len(client_ids)]
            itime = datetime.now() - timedelta(hours=random.randint(1, 48))
            status = 'проведена'
            cur.execute("""
                INSERT INTO issuance (cargo_place_id, client_id, issued_at, status)
                VALUES (%s, %s, %s, %s)
                ON CONFLICT (cargo_place_id) DO NOTHING;
            """, (cpid, clid, itime, status))
        print(f" [16/17] issuance: готово ({len(issued_places)} записей)")

        # =====================================================================
        # 17. E14. Возврат (5 записей из оставшихся грузовых мест)
        # =====================================================================
        returned_places = cargo_place_ids[10:15]
        for i, cpid in enumerate(returned_places):
            clid = client_ids[(i + 2) % len(client_ids)]
            rtime = datetime.now() - timedelta(hours=random.randint(1, 24))
            status = 'проведен'
            cur.execute("""
                INSERT INTO return_item (cargo_place_id, return_id, client_id, returned_at, status)
                VALUES (%s, %s, %s, %s, %s)
                ON CONFLICT (cargo_place_id, return_id) DO NOTHING;
            """, (cpid, 1, clid, rtime, status))
        print(f" [17/17] return_item: готово ({len(returned_places)} записей)")

        conn.commit()
        print("\n УСПЕШНО! Все 17 таблиц пополнены новыми согласованными записями.")

    except Exception as e:
        if conn:
            conn.rollback()
        print(f"\n Ошибка при добавлении данных: {e}")
    finally:
        if cur:
            cur.close()
        if conn:
            conn.close()

if __name__ == "__main__":
    generate_extra_data()