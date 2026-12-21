SET search_path TO ozerova_food, exts;

CREATE TABLE client (
    client_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    login varchar(50) NOT NULL UNIQUE CHECK (length(trim(login)) > 0),
    password varchar(32) NOT NULL CHECK (length(password) = 32 AND trim('0123456789abcdef' FROM password) = ''),
    phone_number char(12) NOT NULL UNIQUE CHECK (length(trim(phone_number)) > 0)
);

CREATE TABLE address (
    address_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    street varchar(100) NOT NULL CHECK (length(trim(street)) > 0),
    house_number varchar(20) NOT NULL CHECK (length(trim(house_number)) > 0),
    apartment_office varchar(20) CHECK (length(trim(apartment_office)) > 0)
);

CREATE UNIQUE INDEX address_place ON address
    (street, house_number, coalesce(apartment_office, ''));

CREATE TABLE client_address (
    client_id uuid REFERENCES client(client_id),
    address_id uuid REFERENCES address(address_id),
    PRIMARY KEY (client_id, address_id)
);

CREATE TABLE restaurant (
    restaurant_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    restaurant_name varchar(100) NOT NULL CHECK (length(trim(restaurant_name)) > 0),
    address_id uuid NOT NULL UNIQUE REFERENCES address(address_id),
    description text NOT NULL CHECK (length(trim(description)) > 0),
    work_start time NOT NULL,
    work_end time NOT NULL,
    inn varchar(12) NOT NULL CHECK (length(trim(inn)) > 0),
    ogrn varchar(15) NOT NULL CHECK (length(trim(ogrn)) > 0),
    checking_account char(20) NOT NULL CHECK (length(trim(checking_account)) > 0),
    rating numeric(4,3) CHECK (rating BETWEEN 0 AND 5),
    status restaurant_status NOT NULL,
    CONSTRAINT restaurant_hours CHECK (work_end > work_start)
);

CREATE TABLE product_category (
    product_category_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    product_category_name varchar(80) NOT NULL CHECK (length(trim(product_category_name)) > 0)
);

CREATE TABLE product (
    product_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    product_name varchar(100) NOT NULL CHECK (length(trim(product_name)) > 0),
    product_category_id uuid NOT NULL REFERENCES product_category(product_category_id),
    price numeric(12,2) NOT NULL CHECK (price >= 0),
    restaurant_id uuid NOT NULL REFERENCES restaurant(restaurant_id),
    photo_url text CHECK (photo_url LIKE 'https://_%' OR photo_url LIKE 'http://_%'),
    rating numeric(4,3) CHECK (rating BETWEEN 0 AND 5),
    status product_status NOT NULL,
    description text NOT NULL CHECK (length(trim(description)) > 0)
);

CREATE TABLE courier (
    courier_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    last_name varchar(60) NOT NULL CHECK (length(trim(last_name)) > 0),
    first_name varchar(60) NOT NULL CHECK (length(trim(first_name)) > 0),
    middle_name varchar(60) NOT NULL CHECK (length(trim(middle_name)) > 0),
    phone_number char(12) NOT NULL CHECK (length(trim(phone_number)) > 0),
    status courier_status NOT NULL,
    hire_date date NOT NULL,
    dismissal_date date,
    coefficient numeric(3,2) NOT NULL DEFAULT 0.1 CHECK (coefficient BETWEEN 0.1 AND 0.5),
    CONSTRAINT courier_dismissal CHECK ((status = 'уволен') = (dismissal_date IS NOT NULL)),
    CONSTRAINT courier_period CHECK (dismissal_date >= hire_date)
);

CREATE TABLE courier_pay (
    year int CHECK (year > 0),
    month int CHECK (month BETWEEN 1 AND 12),
    courier_id uuid REFERENCES courier(courier_id),
    amount numeric(16,2) NOT NULL CHECK (amount >= 0),
    coefficient_used numeric(3,2) NOT NULL CHECK (coefficient_used BETWEEN 0.1 AND 0.5),
    PRIMARY KEY (year, month, courier_id)
);

CREATE TABLE "order" (
    order_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    courier_id uuid NOT NULL REFERENCES courier(courier_id),
    client_id uuid NOT NULL REFERENCES client(client_id),
    address_id uuid NOT NULL REFERENCES address(address_id),
    restaurant_id uuid NOT NULL REFERENCES restaurant(restaurant_id),
    order_timestamp timestamp NOT NULL DEFAULT localtimestamp,
    delivery_timestamp timestamp,
    order_amount numeric(14,2) NOT NULL CHECK (order_amount >= 0),
    commission numeric(14,2) GENERATED ALWAYS AS (round(order_amount * 0.10, 2)) STORED NOT NULL,
    total_amount numeric(14,2) GENERATED ALWAYS AS
        (order_amount + round(order_amount * 0.10, 2)) STORED NOT NULL,
    status order_status NOT NULL,
    pay_status order_pay_status NOT NULL DEFAULT 'ожидает',
    description text NOT NULL CHECK (length(trim(description)) > 0),
    CONSTRAINT order_address FOREIGN KEY (client_id, address_id)
        REFERENCES client_address(client_id, address_id),
    CONSTRAINT order_minimum CHECK (total_amount >= 1000),
    CONSTRAINT order_delivered CHECK ((status = 'доставлен') = (delivery_timestamp IS NOT NULL)),
    CONSTRAINT order_time CHECK (delivery_timestamp >= order_timestamp)
);

CREATE TABLE order_structure (
    order_id uuid REFERENCES "order"(order_id),
    product_id uuid REFERENCES product(product_id),
    quantity numeric(10,3) NOT NULL CHECK (quantity > 0),
    price_at_order numeric(12,2) NOT NULL CHECK (price_at_order >= 0),
    PRIMARY KEY (order_id, product_id)
);

CREATE TABLE payment (
    payment_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    order_id uuid NOT NULL REFERENCES "order"(order_id),
    payment_type payment_type NOT NULL,
    amount numeric(14,2) NOT NULL CHECK (amount >= 1000),
    transaction_id uuid NOT NULL UNIQUE,
    transaction_time timestamp NOT NULL DEFAULT localtimestamp,
    status payment_status NOT NULL
);

CREATE UNIQUE INDEX payment_success ON payment(order_id) WHERE status = 'успех';

CREATE TABLE review (
    review_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    client_id uuid NOT NULL REFERENCES client(client_id),
    review_timestamp timestamp NOT NULL DEFAULT localtimestamp,
    entity_id uuid NOT NULL,
    entity_type review_entity_type NOT NULL,
    order_id uuid NOT NULL REFERENCES "order"(order_id),
    description text NOT NULL CHECK (length(trim(description)) > 0),
    photo_url text CHECK (photo_url LIKE 'https://_%' OR photo_url LIKE 'http://_%'),
    rating numeric(4,3) NOT NULL CHECK (rating BETWEEN 1 AND 5),
    CONSTRAINT review_once UNIQUE (order_id, entity_type, entity_id)
);

CREATE INDEX review_object ON review(entity_type, entity_id);
CREATE INDEX payment_order ON payment(order_id);
CREATE INDEX structure_product ON order_structure(product_id);
CREATE INDEX courier_delivery ON "order"(courier_id, delivery_timestamp) WHERE status = 'доставлен';
