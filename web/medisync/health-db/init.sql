-- Medisync Salud member-portal seed data (health tenant).
--
-- CHAIN POSITION (optional side objective): the player arrives here with a member
-- login LEAKED from the co-hosted bank's Grafana panel (obj-01): member MS-900001 /
-- M3disync-Prtl-2024! (seeded below). The member login is parameterised (NOT
-- injectable). The weakness is the IDOR on informe.php?id= (obj-02): incrementing
-- the id walks the whole table.
--   * Report #4 (Elena Ruiz, psychiatry) is CONFIDENTIAL (flag_slot=1) = the IDOR
--     loot flag (obj-02). Nothing later in the chain depends on it: the Grafana
--     panel already hands over the AetherIndustrial login (obj-03).

CREATE TABLE IF NOT EXISTS miembros (
  id        INT AUTO_INCREMENT PRIMARY KEY,
  member_id VARCHAR(32) UNIQUE,
  password  VARCHAR(128),
  nombre    VARCHAR(128)
);

CREATE TABLE IF NOT EXISTS informes (
  id           INT AUTO_INCREMENT PRIMARY KEY,
  member_id    INT,
  paciente     VARCHAR(128),
  fecha        DATE,
  tipo         VARCHAR(80),
  medico       VARCHAR(128),
  cuerpo       TEXT,
  confidencial TINYINT DEFAULT 0,
  flag_slot    TINYINT DEFAULT 0
);

CREATE TABLE IF NOT EXISTS mensajes (
  id        INT AUTO_INCREMENT PRIMARY KEY,
  member_id INT,
  autor     VARCHAR(32),
  cuerpo    TEXT,
  creado    TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- Member MS-900001 is the credential LEAKED from the bank's Grafana board (the
-- ops team's read-only "portal monitoring" account). Its password matches the one
-- shown on that dashboard. All other passwords are strong (the login is
-- parameterised; you get in with the leaked account, not by guessing).
INSERT INTO miembros (id, member_id, password, nombre) VALUES
  (1, 'MS-100042', 'Rk7!demo-Zx29pq',     'Lucia Romero'),
  (2, 'MS-100108', 'Tg5@mb81-Nveca',      'Marco Ferri'),
  (3, 'MS-100294', 'Qa9#lp47-Wdxur',      'Elena Ruiz'),
  (4, 'MS-100377', 'Hs2$kt63-Bqmoy',      'David Serra'),
  (5, 'MS-900001', 'M3disync-Prtl-2024!', 'Integration Service (PurpleLab)'),
  (6, 'MS-100512', 'Wd4%nr92-Kplav',      'Victor Palau');

-- Report ids are the ?id= used by informe.php (the IDOR parameter).
INSERT INTO informes (id, member_id, paciente, fecha, tipo, medico, cuerpo, confidencial, flag_slot) VALUES
  (1, 1, 'Lucia Romero', '2026-11-28', 'Blood test',        'Dr. Núñez (General Medicine)',
      'Routine blood panel. Values within normal range. No follow-up required. Vitamin D slightly low; supplementation advised.', 0, 0),
  (2, 1, 'Lucia Romero', '2026-10-05', 'Physiotherapy',     'Dr. Alba (Rehabilitation)',
      'Lower-back assessment after minor strain. Recommended stretching routine. Full recovery expected.', 0, 0),
  (3, 2, 'Marco Ferri',  '2026-11-12', 'Cardiology',        'Dr. Vidal (Cardiology)',
      'Follow-up ECG after palpitations. Mild arrhythmia, benign. Reduce caffeine; review in 6 months.', 1, 0),
  (4, 3, 'Elena Ruiz',   '2026-12-02', 'Psychiatry',        'Dr. Mora (Mental Health)',
      "Confidential consultation. Patient reports anxiety and insomnia related to work stress. Prescribed short course of medication and CBT referral. This record is restricted to the patient's care team.", 1, 1),
  (5, 4, 'David Serra',  '2026-09-19', 'Dermatology',       'Dr. Cano (Dermatology)',
      'Mole check. Benign findings. Annual review recommended.', 0, 0),
  (6, 5, 'Integration Service (PurpleLab)', '2026-12-10', 'Service account', 'System',
      'Read-only monitoring account used by PurpleLab operations to verify the member portal is reachable. No clinical data. Automated health check only.', 0, 0),
  -- The AetherIndustrial occupational-health record (another member's data, reached
  -- via the IDOR). No flag and no credential here.
  (7, 6, 'Victor Palau', '2026-12-08', 'Occupational Health', 'Dr. Serrat (Occupational Medicine)',
      "Annual occupational-health screening for AetherIndustrial field operators (contract OCC-2026-114). Fit for duty; no restrictions.\n\nIntegration note (coordination team): screening results are uploaded to the AetherIndustrial operations portal. Operator accounts are managed by the provider's operations team.", 1, 0);

-- Seeded care-team welcome in the demo member's message thread.
INSERT INTO mensajes (member_id, autor, cuerpo) VALUES
  (1, 'care-team', 'Hello and welcome to Medisync secure messaging. Our care team reads your messages during working hours. How can we help you today?');

-- Provider-managed bulk export table. The Medisync application NEVER reads this
-- table (no PHP query touches it); it is written by PurpleLab Managed Hosting's
-- shared backup automation. It is reachable ONLY by direct database access over
-- WEB01's shared `web` network from a CO-HOSTED tenant (the hosting isolation
-- failure, obj-04), NOT through the application and NOT via the report IDOR
-- (obj-02). The cross-tenant flag lives here; Ansible replaces the placeholder
-- with this deployment's real random flag (ctf_flags.xtenant).
CREATE TABLE IF NOT EXISTS provider_exports (
  id       INT AUTO_INCREMENT PRIMARY KEY,
  exported TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  dataset  VARCHAR(64),
  note     TEXT
);

INSERT INTO provider_exports (dataset, note) VALUES
  ('members-pii-full',
     'Nightly PII export generated by PurpleLab Managed Hosting backup automation (deploy-tenant.sh). Full name, date of birth, diagnosis and policy number for all 4,812 Medisync members. Restricted: provider operations only -- must never leave the hosting network.'),
  ('export-batch-key',
     'Batch key the export job signs each nightly archive with (deploy-tenant.sh). Provider operations only -- rotate if a tenant ever gets to read this table. TENANT0{dev-xtenant}');
