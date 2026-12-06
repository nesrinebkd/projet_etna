-- =====================================================================
-- Plateforme de location et vente de logements : schema PostgreSQL
-- Correspond au diagramme ER v2 (16 tables)
-- Note : la table "USER" s'appelle app_user car "user" est un mot reserve.
-- =====================================================================

BEGIN;

CREATE EXTENSION IF NOT EXISTS btree_gist;  -- necessaire pour l'exclusion anti-chevauchement

-- ---------------------------------------------------------------------
-- 1. Utilisateurs, roles, agences
-- ---------------------------------------------------------------------

CREATE TABLE app_user (
    id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    last_name     VARCHAR(100) NOT NULL,
    first_name    VARCHAR(100) NOT NULL,
    email         VARCHAR(255) NOT NULL UNIQUE,
    password_hash VARCHAR(255) NOT NULL,           -- jamais de mot de passe en clair
    birth_date    DATE,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at    TIMESTAMPTZ                       -- suppression logique (RGPD)
);

CREATE TABLE role (
    id    BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name  VARCHAR(100) NOT NULL,
    code  VARCHAR(50)  NOT NULL UNIQUE              -- ex. GUEST, HOST, AGENT, ADMIN
);

CREATE TABLE user_role (
    user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
    role_id BIGINT NOT NULL REFERENCES role(id)     ON DELETE RESTRICT,
    PRIMARY KEY (user_id, role_id)
);

CREATE TABLE agency (
    id                       BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name                     VARCHAR(200) NOT NULL,
    siret                    CHAR(14)     NOT NULL UNIQUE
                             CHECK (siret ~ '^[0-9]{14}$'),
    professional_card_number VARCHAR(50),           -- carte professionnelle (loi Hoguet)
    created_at               TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE agency_member (
    agency_id   BIGINT NOT NULL REFERENCES agency(id)   ON DELETE CASCADE,
    user_id     BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
    member_role VARCHAR(50) NOT NULL DEFAULT 'AGENT',
    PRIMARY KEY (agency_id, user_id)
);

-- ---------------------------------------------------------------------
-- 2. Referentiels : type de bien, type d'annonce
-- ---------------------------------------------------------------------

CREATE TABLE property_type (
    id    BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    code  VARCHAR(50)  NOT NULL UNIQUE,             -- APARTMENT, HOUSE, STUDIO...
    label VARCHAR(100) NOT NULL
);

CREATE TABLE announcement_type (
    id    BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    code  VARCHAR(50)  NOT NULL UNIQUE,             -- SHORT_TERM, LONG_TERM, SALE
    label VARCHAR(100) NOT NULL
);

-- ---------------------------------------------------------------------
-- 3. Annonces et conditions par type
-- ---------------------------------------------------------------------

CREATE TABLE announcement (
    id               BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    owner_id         BIGINT NOT NULL REFERENCES app_user(id),
    agency_id        BIGINT REFERENCES agency(id),   -- NULL = particulier
    property_type_id BIGINT NOT NULL REFERENCES property_type(id),
    type_id          BIGINT NOT NULL REFERENCES announcement_type(id),
    title            VARCHAR(200) NOT NULL,
    description      TEXT,
    address          VARCHAR(300) NOT NULL,
    status           VARCHAR(20)  NOT NULL DEFAULT 'DRAFT'
                     CHECK (status IN ('DRAFT','PUBLISHED','SUSPENDED','ARCHIVED')),
    created_at       TIMESTAMPTZ  NOT NULL DEFAULT now()
);

CREATE TABLE short_term_terms (
    announcement_id     BIGINT PRIMARY KEY REFERENCES announcement(id) ON DELETE CASCADE,
    price_per_night     NUMERIC(10,2) NOT NULL CHECK (price_per_night >= 0),
    max_guests          INT NOT NULL CHECK (max_guests > 0),
    min_nights          INT NOT NULL DEFAULT 1 CHECK (min_nights > 0),
    cancellation_policy VARCHAR(30) NOT NULL DEFAULT 'FLEXIBLE'
);

CREATE TABLE long_term_terms (
    announcement_id BIGINT PRIMARY KEY REFERENCES announcement(id) ON DELETE CASCADE,
    monthly_rent    NUMERIC(10,2) NOT NULL CHECK (monthly_rent >= 0),
    charges         NUMERIC(10,2) NOT NULL DEFAULT 0 CHECK (charges >= 0),
    deposit         NUMERIC(10,2) NOT NULL DEFAULT 0 CHECK (deposit >= 0),
    energy_class    CHAR(1) CHECK (energy_class IN ('A','B','C','D','E','F','G')),
    available_from  DATE
);

CREATE TABLE sale_terms (
    announcement_id      BIGINT PRIMARY KEY REFERENCES announcement(id) ON DELETE CASCADE,
    sale_price           NUMERIC(12,2) NOT NULL CHECK (sale_price >= 0),
    condo_charges_amount NUMERIC(10,2) CHECK (condo_charges_amount >= 0),  -- charges de copropriete
    condo_charges_period VARCHAR(10)
                         CHECK (condo_charges_period IN ('MONTHLY','QUARTERLY','YEARLY'))
);

-- ---------------------------------------------------------------------
-- 4. Reservations, disponibilites, paiements, avis
-- ---------------------------------------------------------------------

CREATE TABLE booking (
    id                      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id                 BIGINT NOT NULL REFERENCES app_user(id),
    announcement_id         BIGINT NOT NULL REFERENCES announcement(id),
    start_date              DATE NOT NULL,
    end_date                DATE NOT NULL,
    total_price             NUMERIC(10,2) NOT NULL CHECK (total_price >= 0),  -- prix fige a la reservation
    status                  VARCHAR(20) NOT NULL DEFAULT 'PENDING_PAYMENT'
                            CHECK (status IN ('PENDING_PAYMENT','CONFIRMED','CANCELLED','EXPIRED','COMPLETED')),
    payment_mode            VARCHAR(10) NOT NULL DEFAULT 'IMMEDIATE'
                            CHECK (payment_mode IN ('IMMEDIATE','DEFERRED','NONE')),
    payment_due_at          TIMESTAMPTZ,            -- date limite si paiement differe
    free_cancellation_until TIMESTAMPTZ,            -- annulation gratuite avant cette date
    cancelled_at            TIMESTAMPTZ,
    created_at              TIMESTAMPTZ NOT NULL DEFAULT now(),
    CHECK (end_date > start_date),
    CHECK (payment_mode <> 'DEFERRED' OR payment_due_at IS NOT NULL),
    CHECK (status <> 'CANCELLED' OR cancelled_at IS NOT NULL),
    -- interdit deux reservations actives qui se chevauchent sur le meme logement
    CONSTRAINT booking_no_overlap EXCLUDE USING gist (
        announcement_id WITH =,
        daterange(start_date, end_date, '[)') WITH &&
    ) WHERE (status IN ('PENDING_PAYMENT','CONFIRMED'))
);

CREATE TABLE availability (
    id              BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    announcement_id BIGINT NOT NULL REFERENCES announcement(id) ON DELETE CASCADE,
    start_date      DATE NOT NULL,
    end_date        DATE NOT NULL,
    state           VARCHAR(10) NOT NULL DEFAULT 'AVAILABLE'
                    CHECK (state IN ('AVAILABLE','BOOKED','BLOCKED','PENDING')),
    booking_id      BIGINT REFERENCES booking(id) ON DELETE SET NULL,
    CHECK (end_date > start_date),
    CHECK (state <> 'BOOKED' OR booking_id IS NOT NULL)
);

CREATE TABLE payment (
    id           BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    booking_id   BIGINT NOT NULL REFERENCES booking(id),
    provider_ref VARCHAR(100) NOT NULL,             -- reference chez le prestataire, jamais de donnees carte
    amount       NUMERIC(10,2) NOT NULL CHECK (amount >= 0),
    status       VARCHAR(15) NOT NULL DEFAULT 'PENDING'
                 CHECK (status IN ('PENDING','PAID','FAILED','REFUNDED')),
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE review (
    id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    booking_id BIGINT NOT NULL UNIQUE REFERENCES booking(id),   -- un avis par reservation
    rating     INT NOT NULL CHECK (rating BETWEEN 1 AND 5),
    comment    TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE visit_request (
    id              BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id         BIGINT NOT NULL REFERENCES app_user(id),
    announcement_id BIGINT NOT NULL REFERENCES announcement(id),
    requested_at    TIMESTAMPTZ NOT NULL,
    status          VARCHAR(15) NOT NULL DEFAULT 'PENDING'
                    CHECK (status IN ('PENDING','ACCEPTED','REFUSED','CANCELLED'))
);

-- ---------------------------------------------------------------------
-- 5. Index
-- ---------------------------------------------------------------------

CREATE INDEX idx_announcement_owner     ON announcement(owner_id);
CREATE INDEX idx_announcement_agency    ON announcement(agency_id);
CREATE INDEX idx_announcement_type      ON announcement(type_id, status);
CREATE INDEX idx_announcement_property  ON announcement(property_type_id);
CREATE INDEX idx_availability_dates     ON availability(announcement_id, start_date, end_date);
CREATE INDEX idx_booking_user           ON booking(user_id);
CREATE INDEX idx_booking_announcement   ON booking(announcement_id);
CREATE INDEX idx_payment_booking        ON payment(booking_id);
CREATE INDEX idx_visit_request_ann      ON visit_request(announcement_id);

-- ---------------------------------------------------------------------
-- 6. Donnees de reference
-- ---------------------------------------------------------------------

INSERT INTO role (name, code) VALUES
    ('Utilisateur', 'USER'),
    ('Hote / vendeur', 'HOST'),
    ('Agent d''agence', 'AGENT'),
    ('Administrateur', 'ADMIN');

INSERT INTO announcement_type (code, label) VALUES
    ('SHORT_TERM', 'Location courte duree'),
    ('LONG_TERM',  'Location longue duree'),
    ('SALE',       'Vente');

INSERT INTO property_type (code, label) VALUES
    ('APARTMENT', 'Appartement'),
    ('HOUSE',     'Maison'),
    ('STUDIO',    'Studio'),
    ('VILLA',     'Villa'),
    ('LAND',      'Terrain');

COMMIT;
