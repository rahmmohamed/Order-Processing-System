-- =====================================================================
-- OrderFlow - Order Processing System
-- schema.sql - PostgreSQL
-- Aligné sur : Business Rules v1.0 (BR-01..BR-16) et UML Class Diagram V1
--
-- Conventions :
--   * Montants      -> NUMERIC(12,2)   (équivalent BigDecimal)
--   * Dates         -> TIMESTAMP       (équivalent LocalDateTime)
--   * Enums         -> VARCHAR + CHECK (compatible @Enumerated(EnumType.STRING))
--   * Clés primaires -> BIGINT IDENTITY (équivalent Long)
--   * Items marqués "PROPOSED" = suggestions non encore approuvées
-- =====================================================================

BEGIN;

-- Nettoyage (dev uniquement : à retirer avant la production)
DROP TABLE IF EXISTS payments    CASCADE;
DROP TABLE IF EXISTS order_items CASCADE;
DROP TABLE IF EXISTS orders      CASCADE;
DROP TABLE IF EXISTS inventory   CASCADE;
DROP TABLE IF EXISTS products    CASCADE;
DROP TABLE IF EXISTS customers   CASCADE;

-- ---------------------------------------------------------------------
-- 1. customers  (BR-01, BR-11, BR-13)
--    Le rôle (CUSTOMER / ADMIN) pilote l'autorisation.
-- ---------------------------------------------------------------------
CREATE TABLE customers (
    id             BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    email          VARCHAR(255) NOT NULL,
    password_hash  VARCHAR(255) NOT NULL,          -- hash uniquement, jamais en clair
    first_name     VARCHAR(100) NOT NULL,
    last_name      VARCHAR(100) NOT NULL,
    role           VARCHAR(20)  NOT NULL DEFAULT 'CUSTOMER',
    created_at     TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT ck_customers_role CHECK (role IN ('CUSTOMER', 'ADMIN'))
);

-- Email unique, insensible à la casse
CREATE UNIQUE INDEX ux_customers_email ON customers (LOWER(email));

-- ---------------------------------------------------------------------
-- 2. products  (BR-02)
--    current_price peut changer sans impacter les commandes existantes (BR-09).
-- ---------------------------------------------------------------------
CREATE TABLE products (
    id             BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name           VARCHAR(255)  NOT NULL,
    description    TEXT,
    current_price  NUMERIC(12,2) NOT NULL,
    active         BOOLEAN       NOT NULL DEFAULT TRUE,

    CONSTRAINT ck_products_price CHECK (current_price >= 0)
);

-- ---------------------------------------------------------------------
-- 3. inventory  (BR-04, BR-05, BR-06, BR-07, BR-11, BR-12)
--    Composition 1-1 avec products : un produit = un enregistrement.
--    available_stock = physical_stock - reserved_stock  (DÉRIVÉ, non stocké)
-- ---------------------------------------------------------------------
CREATE TABLE inventory (
    id              BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    product_id      BIGINT  NOT NULL,
    physical_stock  INTEGER NOT NULL DEFAULT 0,
    reserved_stock  INTEGER NOT NULL DEFAULT 0,
    version         BIGINT  NOT NULL DEFAULT 0,    -- PROPOSED : optimistic locking (@Version)

    CONSTRAINT fk_inventory_product
        FOREIGN KEY (product_id) REFERENCES products (id) ON DELETE CASCADE,
    CONSTRAINT ux_inventory_product UNIQUE (product_id),          -- relation 1-1

    CONSTRAINT ck_inventory_physical_non_negative CHECK (physical_stock >= 0),
    CONSTRAINT ck_inventory_reserved_non_negative CHECK (reserved_stock >= 0),
    -- BR-05 / BR-12 : le disponible ne peut jamais être négatif,
    -- même en cas de concurrence (filet de sécurité final côté base).
    CONSTRAINT ck_inventory_reserved_lte_physical CHECK (reserved_stock <= physical_stock)
);

-- ---------------------------------------------------------------------
-- 4. orders  (BR-01, BR-06, BR-07, BR-10, BR-13, BR-15)
-- ---------------------------------------------------------------------
CREATE TABLE orders (
    id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_number  VARCHAR(50)   NOT NULL,
    customer_id   BIGINT        NOT NULL,
    status        VARCHAR(20)   NOT NULL DEFAULT 'PENDING_PAYMENT',
    total_amount  NUMERIC(12,2) NOT NULL DEFAULT 0,
    created_at    TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at    TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    cancelled_at  TIMESTAMP,

    CONSTRAINT ux_orders_order_number UNIQUE (order_number),
    CONSTRAINT fk_orders_customer
        FOREIGN KEY (customer_id) REFERENCES customers (id),   -- BR-13 : propriété

    CONSTRAINT ck_orders_status CHECK (status IN (
        'PENDING_PAYMENT', 'CONFIRMED', 'PROCESSING',
        'SHIPPED', 'DELIVERED', 'CANCELLED')),
    CONSTRAINT ck_orders_total_non_negative CHECK (total_amount >= 0),
    -- Une commande annulée doit avoir sa date d'annulation
    CONSTRAINT ck_orders_cancelled_at CHECK (
        status <> 'CANCELLED' OR cancelled_at IS NOT NULL)
);

CREATE INDEX ix_orders_customer_id ON orders (customer_id);
CREATE INDEX ix_orders_status      ON orders (status);

-- ---------------------------------------------------------------------
-- 5. order_items  (BR-03, BR-09, BR-15)
--    unit_price = snapshot du prix au moment de la création (BR-09).
--    Composition : supprimés avec leur commande.
-- ---------------------------------------------------------------------
CREATE TABLE order_items (
    id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id    BIGINT        NOT NULL,
    product_id  BIGINT        NOT NULL,
    quantity    INTEGER       NOT NULL,
    unit_price  NUMERIC(12,2) NOT NULL,
    subtotal    NUMERIC(12,2) NOT NULL,

    CONSTRAINT fk_order_items_order
        FOREIGN KEY (order_id) REFERENCES orders (id) ON DELETE CASCADE,
    CONSTRAINT fk_order_items_product
        FOREIGN KEY (product_id) REFERENCES products (id) ON DELETE RESTRICT,

    CONSTRAINT ck_order_items_quantity   CHECK (quantity > 0),                       -- BR-03
    CONSTRAINT ck_order_items_unit_price CHECK (unit_price >= 0),
    CONSTRAINT ck_order_items_subtotal   CHECK (subtotal = unit_price * quantity),   -- BR-15

    -- PROPOSED : un produit ne apparaît qu'une fois par commande
    CONSTRAINT ux_order_items_order_product UNIQUE (order_id, product_id)
);

CREATE INDEX ix_order_items_product_id ON order_items (product_id);

-- ---------------------------------------------------------------------
-- 6. payments  (BR-06, BR-07, BR-08, BR-14)
--    Plusieurs tentatives possibles (0..*), mais UN SEUL SUCCESS par commande.
-- ---------------------------------------------------------------------
CREATE TABLE payments (
    id                 BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    payment_reference  VARCHAR(50)   NOT NULL,
    order_id           BIGINT        NOT NULL,
    amount             NUMERIC(12,2) NOT NULL,
    status             VARCHAR(20)   NOT NULL DEFAULT 'PENDING',
    idempotency_key    VARCHAR(100)  NOT NULL,
    created_at         TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    processed_at       TIMESTAMP,

    CONSTRAINT ux_payments_reference UNIQUE (payment_reference),
    -- PROPOSED : portée globale de la clé d'idempotence (question ouverte n°10)
    CONSTRAINT ux_payments_idempotency_key UNIQUE (idempotency_key),

    CONSTRAINT fk_payments_order
        FOREIGN KEY (order_id) REFERENCES orders (id),

    CONSTRAINT ck_payments_status CHECK (status IN (
        'PENDING', 'SUCCESS', 'FAILED', 'UNKNOWN', 'REFUNDED')),
    CONSTRAINT ck_payments_amount CHECK (amount > 0)
);

CREATE INDEX ix_payments_order_id ON payments (order_id);

-- BR-08 : une commande ne peut pas être payée avec succès plus d'une fois.
-- Index unique PARTIEL : au plus une ligne SUCCESS par commande.
CREATE UNIQUE INDEX ux_payments_one_success_per_order
    ON payments (order_id)
    WHERE status = 'SUCCESS';

COMMIT;

-- =====================================================================
-- Ce que le SQL ne peut PAS garantir seul (à gérer en Java / Spring) :
--   * BR-16 : atomicité création commande + réservations -> @Transactional
--   * BR-04 : réserver AVANT le paiement -> ordre des opérations du service
--   * BR-02 : produit actif -> validation avant réservation
--   * BR-05 : concurrence -> locking (version / SELECT ... FOR UPDATE),
--             verrous pris dans un ordre cohérent (par product_id)
--   * BR-01/11/13 : autorisation -> Spring Security
--   * total_amount = SUM(items.subtotal) -> calculé par Order.calculateTotal()
-- =====================================================================
