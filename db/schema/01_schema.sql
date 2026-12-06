-- FOOD-101. Схема и типы
BEGIN;
CREATE SCHEMA ozerova_food;
SET LOCAL search_path = ozerova_food, pg_catalog;

CREATE TYPE restaurant_status AS ENUM ('активен','неактивен');
CREATE TYPE product_status AS ENUM ('доступно','нет_в_наличии','архив');
CREATE TYPE courier_status AS ENUM ('свободен','занят','на_доставке','уволен');
CREATE TYPE order_status AS ENUM ('создан','готовится','в_доставке','доставлен','отменён');
CREATE TYPE order_payment_status AS ENUM ('ожидает','оплачен','ошибка');
CREATE TYPE payment_status AS ENUM ('успех','ошибка','в_обработке');
CREATE TYPE payment_type AS ENUM ('карта','наличные','безнал');
CREATE TYPE review_entity AS ENUM ('блюдо','ресторан','заказ');
CREATE DOMAIN required_text AS text CHECK (btrim(VALUE) <> '');
COMMIT;
