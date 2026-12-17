## 2.4. Разработка триггеров

В MySQL триггер автоматически выполняется для каждой строки, затронутой `INSERT`, `UPDATE` или `DELETE`, до (`BEFORE`) или после (`AFTER`) записи. При вставке доступен образ `NEW`, при удалении — `OLD`, при обновлении — оба. Блок `BEFORE` может менять присваиваемые столбцы `NEW` [@mysql_trigger_syntax].

Два триггера `tickets` разделяют выдачу и изменение состояния билета. В их условиях `<=>` сравнивает значения с учётом `NULL`, а `BINARY` — коды и номера побайтово. Определения взяты из `sql/04_triggers.sql` ([приложение Г](../APPENDICES.md#приложение-г--триггеры)).

### T01. Проверка выдачи и фиксация цены

До вставки T01 требует `ISSUED` без отметок использования и отмены. Тариф должен быть активен на дату заказа, границы действия включительны. Для `TOUR` обязателен сеанс, для `ADMISSION` — его отсутствие. При нарушении возникает `SQLSTATE '45000'`; при успехе триггер копирует цену тарифа в билет. Вместимость контролируется процедурой продажи, совпадение даты сеанса — составным FK.

```sql
DELIMITER $$
CREATE TRIGGER trg_tickets_before_insert
BEFORE INSERT ON tickets
FOR EACH ROW
BEGIN
    DECLARE v_order_date DATE;
    DECLARE v_tariff_kind VARCHAR(20);
    DECLARE v_tariff_price DECIMAL(10,2);
    DECLARE v_tariff_from DATE;
    DECLARE v_tariff_to DATE;
    DECLARE v_tariff_active BOOLEAN;

    IF BINARY NEW.status <> BINARY 'ISSUED'
       OR NEW.used_at IS NOT NULL OR NEW.cancelled_at IS NOT NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'New tickets must start as ISSUED without timestamps';
    END IF;

    -- One consistent read per referenced row; missing rows leave the selected
    -- NOT NULL value NULL, which is handled explicitly before use.
    SELECT DATE(created_at) INTO v_order_date
      FROM orders WHERE order_id = NEW.order_id;
    IF v_order_date IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Ticket order does not exist';
    END IF;

    SELECT ticket_kind, price_usd, valid_from, valid_to, is_active
      INTO v_tariff_kind, v_tariff_price, v_tariff_from, v_tariff_to, v_tariff_active
      FROM ticket_tariffs WHERE tariff_id = NEW.tariff_id;
    IF v_tariff_price IS NULL OR v_tariff_from IS NULL OR v_tariff_active IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Ticket tariff does not exist';
    END IF;
    SET v_tariff_kind = UPPER(v_tariff_kind);
    IF v_tariff_kind NOT IN ('ADMISSION', 'TOUR') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Unsupported ticket tariff kind';
    END IF;

    IF v_tariff_active <> 1
       OR v_order_date < v_tariff_from
       OR (v_tariff_to IS NOT NULL AND v_order_date > v_tariff_to) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Ticket tariff is inactive or not valid on order date';
    END IF;

    IF (v_tariff_kind = 'ADMISSION' AND NEW.session_id IS NOT NULL)
       OR (v_tariff_kind = 'TOUR' AND NEW.session_id IS NULL) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'ADMISSION requires no session; TOUR requires a session';
    END IF;

    -- The composite session/date FK validates that a supplied session belongs
    -- to visit_date. Capacity and concurrent availability belong to P01.
    SET NEW.paid_price_usd = v_tariff_price;
END$$
DELIMITER ;
```

Для демонстрации на одноразовой схеме подготовлены открытая дата `@day` и заказ `@ord`. До вставки подсчёт по заказу вернул ноль билетов, а для активного входного тарифа 1 получена цена 30,00 USD (рисунок 17). В команду вставки передано нулевое техническое значение.

::: {#fig-t01-before}
Место вставки: `../assets/screenshots/17-t01-before.png`.

Рисунок 17 — Тариф и отсутствие билета до срабатывания T01
:::

```sql
INSERT INTO tickets
    (ticket_number, order_id, tariff_id, visit_date, session_id, paid_price_usd, status)
VALUES ('EDU-DEMO-TICKET', @ord, 1, @day, NULL, 0, 'ISSUED');
SELECT ticket_number, paid_price_usd, status FROM tickets WHERE order_id = @ord;
```

В отдельном прогоне запрос после вставки вернул `EDU-DEMO-TICKET`, `30.00`, `ISSUED`: значение, переданное на вход, заменено по тарифу. Результат предусмотрен на рисунке 18.

::: {#fig-t01-after}
Место вставки: `../assets/screenshots/18-t01-after.png`.

Рисунок 18 — Фиксация цены 30,00 USD после срабатывания T01
:::

### T02. Изменение состояния выданного билета

T02 сохраняет неизменными реквизиты продажи. Из `ISSUED` допустимы переходы в `USED` и `CANCELLED`, а также обновление без изменений. Конечные состояния закрыты для обновления. Отметка использования или отмены не может предшествовать заказу. Использование допускается только в текущий музейный день, совпадающий с датой визита, и без будущей отметки. Для отмены верхней границы по текущему времени нет.

```sql
DELIMITER $$
CREATE TRIGGER trg_tickets_before_update
BEFORE UPDATE ON tickets
FOR EACH ROW
BEGIN
    DECLARE v_order_created DATETIME(6);
    DECLARE v_local_now DATETIME(6);

    IF NOT (NEW.ticket_id <=> OLD.ticket_id)
       OR NOT (BINARY NEW.ticket_number <=> BINARY OLD.ticket_number)
       OR NOT (NEW.order_id <=> OLD.order_id)
       OR NOT (NEW.tariff_id <=> OLD.tariff_id)
       OR NOT (NEW.visit_date <=> OLD.visit_date)
       OR NOT (NEW.session_id <=> OLD.session_id)
       OR NOT (NEW.paid_price_usd <=> OLD.paid_price_usd) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Ticket sale details are immutable';
    END IF;

    IF BINARY OLD.status <> BINARY 'ISSUED' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Terminal tickets cannot be updated';
    END IF;

    IF BINARY NEW.status = BINARY OLD.status THEN
        IF NEW.used_at <=> OLD.used_at AND NEW.cancelled_at <=> OLD.cancelled_at THEN
            -- A true no-op is permitted for an ISSUED ticket.
            SET NEW.status = OLD.status;
        ELSE
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'ISSUED ticket timestamps cannot be edited';
        END IF;
    ELSEIF BINARY NEW.status = BINARY 'USED' THEN
        IF NEW.used_at IS NULL OR NEW.cancelled_at IS NOT NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'USED requires used_at and forbids cancelled_at';
        END IF;
        SELECT created_at INTO v_order_created
          FROM orders WHERE order_id = OLD.order_id;
        IF NEW.used_at < v_order_created THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Ticket use cannot precede order creation';
        END IF;
        IF DATE(NEW.used_at) <> OLD.visit_date THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Ticket may only be used on its visit date';
        END IF;
        SET v_local_now = CONVERT_TZ(UTC_TIMESTAMP(6), '+00:00', 'America/New_York');
        IF v_local_now IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'America/New_York time zone is unavailable';
        END IF;
        IF DATE(v_local_now) <> OLD.visit_date THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Ticket use operation is only allowed on its visit date';
        END IF;
        IF NEW.used_at > v_local_now THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Ticket use time must not be in the future (New York time)';
        END IF;
    ELSEIF BINARY NEW.status = BINARY 'CANCELLED' THEN
        IF NEW.cancelled_at IS NULL OR NEW.used_at IS NOT NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'CANCELLED requires cancelled_at and forbids used_at';
        END IF;
        SELECT created_at INTO v_order_created
          FROM orders WHERE order_id = OLD.order_id;
        IF NEW.cancelled_at < v_order_created THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Ticket cancellation cannot precede order creation';
        END IF;
    ELSE
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Only ISSUED to USED or ISSUED to CANCELLED is allowed';
    END IF;
END$$
DELIMITER ;
```

В демонстрации использован тот же билет с исходным состоянием `ISSUED` и ценой 30,00 USD; начальное состояние предусмотрено на рисунке 19.

::: {#fig-t02-before}
Место вставки: `../assets/screenshots/19-t02-before.png`.

Рисунок 19 — Билет в статусе `ISSUED` перед отменой
:::

```sql
UPDATE tickets
SET status = 'CANCELLED',
    cancelled_at = CONVERT_TZ(UTC_TIMESTAMP(6), '+00:00', 'America/New_York')
WHERE order_id = @ord;

SELECT ticket_number, paid_price_usd, status, cancelled_at IS NOT NULL AS has_cancel_time
FROM tickets WHERE order_id = @ord;
```

После обновления зафиксированы `CANCELLED`, неизменная цена `30.00` и `has_cancel_time = 1` (рисунок 20). Отдельно в TC19 повторное обновление билета, уже находящегося в `USED`, завершилось отказом `1644 / 45000`.

::: {#fig-t02-after}
Место вставки: `../assets/screenshots/20-t02-after.png`.

Рисунок 20 — Результат отмены билета после срабатывания T02
:::

### Результаты проверок и границы действия

В TC17 цена бесплатного билета составила 0,00 USD. В TC18 старая цена сохранилась после продажи по новой версии тарифа. В P09 несовместимые сочетания тарифа и сеанса (H2, H3) и неактивный тариф (H5) отклонены с `45000`. В TC20 отмена освободила одно место в представлении; откат `UPDATE` восстановил исходное состояние.

T01 и T02 не запускаются при редактировании записи тарифа или заказа как таковой. Поэтому сохранённая цена билета защищена от прямой замены в строке, но изменение вида тарифа или времени связанного заказа способно нарушить согласованность операции. Оба триггера также не ограничивают прямую продажу по вместимости и не запрещают удаление самой строки билета. Эти границы подтверждены аудитом BR-15, BR-21 и BR-31–33 [@moma_project].
