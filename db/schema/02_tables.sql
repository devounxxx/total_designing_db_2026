-- FOOD-101. Таблицы, ключи и индексы
BEGIN;
SET LOCAL search_path = ozerova_food, pg_catalog;

CREATE TABLE client (
    client_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    login required_text NOT NULL UNIQUE,
    password varchar(32) NOT NULL CHECK (password ~ '^[0-9a-f]{32}$'),
    phone_number required_text NOT NULL UNIQUE
);
CREATE TABLE address (
    address_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    street required_text NOT NULL,
    house_number required_text NOT NULL,
    apartment_office required_text,
    UNIQUE NULLS NOT DISTINCT (street, house_number, apartment_office)
);
CREATE TABLE client_address (
    client_id uuid REFERENCES client,
    address_id uuid REFERENCES address,
    PRIMARY KEY (client_id, address_id)
);
CREATE TABLE restaurant (
    restaurant_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    restaurant_name required_text NOT NULL,
    address_id uuid NOT NULL UNIQUE REFERENCES address,
    description required_text NOT NULL,
    work_start time NOT NULL,
    work_end time NOT NULL CHECK (work_end > work_start),
    company_details required_text NOT NULL,
    rating numeric(3,2) CHECK (rating BETWEEN 0 AND 5),
    status restaurant_status NOT NULL
);
CREATE TABLE courier (
    courier_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    fio required_text NOT NULL,
    phone_number required_text NOT NULL,
    status courier_status NOT NULL,
    hire_date date NOT NULL,
    dismissal_date date,
    coefficient numeric(3,2) NOT NULL DEFAULT 0.1 CHECK (coefficient BETWEEN 0.1 AND 0.5),
    CHECK ((status = 'уволен') = (dismissal_date IS NOT NULL)),
    CHECK (dismissal_date >= hire_date)
);
CREATE TABLE courier_pay (
    year integer NOT NULL,
    month integer NOT NULL CHECK (month BETWEEN 1 AND 12),
    courier_id uuid REFERENCES courier,
    amount numeric(16,2) NOT NULL CHECK (amount >= 0 AND amount <> 'NaN'),
    coefficient_used numeric(3,2) NOT NULL CHECK (coefficient_used BETWEEN 0.1 AND 0.5),
    PRIMARY KEY (year, month, courier_id)
);
CREATE TABLE product_category (
    product_category_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    product_category_name required_text NOT NULL
);
CREATE TABLE product (
    product_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    product_name required_text NOT NULL,
    price numeric(12,2) NOT NULL CHECK (price >= 0 AND price <> 'NaN'),
    product_category_id uuid NOT NULL REFERENCES product_category,
    restaurant_id uuid NOT NULL REFERENCES restaurant,
    photo_url text,
    rating numeric(3,2) CHECK (rating BETWEEN 0 AND 5),
    status product_status NOT NULL,
    description required_text NOT NULL
);
CREATE TABLE "order" (
    order_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    courier_id uuid NOT NULL REFERENCES courier,
    client_id uuid NOT NULL REFERENCES client,
    address_id uuid NOT NULL REFERENCES address,
    restaurant_id uuid NOT NULL REFERENCES restaurant,
    order_timestamp timestamp NOT NULL,
    delivery_timestamp timestamp,
    order_amount numeric(14,2) NOT NULL CHECK (order_amount <> 'NaN'),
    commission numeric(14,2) GENERATED ALWAYS AS (round(order_amount * 0.10, 2)) STORED,
    total_amount numeric(15,2) GENERATED ALWAYS AS (order_amount + round(order_amount * 0.10, 2)) STORED,
    status order_status NOT NULL,
    pay_status order_payment_status NOT NULL DEFAULT 'ожидает',
    description text NOT NULL DEFAULT '',
    CHECK (total_amount >= 1000),
    CHECK ((status = 'доставлен') = (delivery_timestamp IS NOT NULL)),
    CHECK (delivery_timestamp >= order_timestamp),
    FOREIGN KEY (client_id, address_id) REFERENCES client_address,
    UNIQUE (order_id, client_id),
    UNIQUE (order_id, restaurant_id),
    UNIQUE (order_id, total_amount)
);
CREATE TABLE order_structure (
    order_id uuid REFERENCES "order",
    product_id uuid REFERENCES product,
    quantity numeric(12,3) NOT NULL CHECK (quantity > 0 AND quantity <> 'NaN'),
    unit_price numeric(12,2) NOT NULL CHECK (unit_price >= 0 AND unit_price <> 'NaN'),
    PRIMARY KEY (order_id, product_id)
);
CREATE TABLE payment (
    payment_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    order_id uuid NOT NULL,
    payment_type payment_type NOT NULL,
    amount numeric(15,2) NOT NULL,
    transaction_ref required_text NOT NULL UNIQUE,
    transaction_timestamp timestamp NOT NULL,
    status payment_status NOT NULL,
    FOREIGN KEY (order_id, amount) REFERENCES "order"(order_id, total_amount)
);
CREATE UNIQUE INDEX one_success_per_order ON payment(order_id) WHERE status = 'успех';
CREATE INDEX payment_by_order ON payment(order_id);

CREATE TABLE review (
    review_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    client_id uuid NOT NULL REFERENCES client,
    order_id uuid NOT NULL,
    review_timestamp timestamp NOT NULL,
    entity_id uuid NOT NULL,
    entity_type review_entity NOT NULL,
    description required_text NOT NULL,
    photo_url text,
    rating numeric(3,2) NOT NULL CHECK (rating BETWEEN 1 AND 5),
    product_target uuid GENERATED ALWAYS AS
        (CASE WHEN entity_type = 'блюдо' THEN entity_id END) STORED,
    restaurant_target uuid GENERATED ALWAYS AS
        (CASE WHEN entity_type = 'ресторан' THEN entity_id END) STORED,
    CHECK (entity_type <> 'заказ' OR entity_id = order_id),
    UNIQUE (order_id, entity_type, entity_id),
    FOREIGN KEY (order_id, client_id) REFERENCES "order"(order_id, client_id),
    FOREIGN KEY (order_id, product_target) REFERENCES order_structure(order_id, product_id),
    FOREIGN KEY (order_id, restaurant_target) REFERENCES "order"(order_id, restaurant_id)
);
CREATE INDEX review_by_target ON review(entity_type, entity_id);
CREATE INDEX orders_delivered_by_date ON "order"(order_timestamp, courier_id) WHERE status = 'доставлен';
COMMIT;
