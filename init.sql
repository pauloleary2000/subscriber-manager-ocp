-- Bootstrap schema for fresh Podman/MySQL deploys (mounted by deploy.sh).
-- Runs only on first volume init via /docker-entrypoint-initdb.d/.

CREATE DATABASE IF NOT EXISTS video_service;
USE video_service;

CREATE TABLE IF NOT EXISTS subscribers (
  id INT NOT NULL AUTO_INCREMENT,
  firstname CHAR(30) NOT NULL DEFAULT '',
  lastname CHAR(30) NOT NULL DEFAULT '',
  email CHAR(30) NOT NULL DEFAULT '',
  userid CHAR(30) NOT NULL DEFAULT '',
  expirydate CHAR(30) NOT NULL DEFAULT '',
  connections INT NOT NULL DEFAULT 1,
  notes VARCHAR(100) NOT NULL DEFAULT '',
  PRIMARY KEY (id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS app_settings (
  setting_key VARCHAR(64) NOT NULL,
  setting_value TEXT,
  PRIMARY KEY (setting_key)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS event_logs (
  id INT NOT NULL AUTO_INCREMENT,
  created_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP,
  category VARCHAR(32) NOT NULL,
  action VARCHAR(64) NOT NULL,
  actor VARCHAR(64) DEFAULT '',
  ip_addr VARCHAR(64) DEFAULT '',
  details TEXT,
  PRIMARY KEY (id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS telegram_messages (
  id INT NOT NULL AUTO_INCREMENT,
  update_id BIGINT DEFAULT NULL,
  chat_id VARCHAR(64) NOT NULL,
  chat_title VARCHAR(255) DEFAULT '',
  sender_name VARCHAR(255) DEFAULT '',
  message_text TEXT,
  msg_timestamp INT DEFAULT 0,
  created_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY update_id (update_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS finance_ledger (
  id INT NOT NULL AUTO_INCREMENT,
  entry_date DATE NOT NULL,
  entry_type VARCHAR(24) NOT NULL,
  subscriber_id INT DEFAULT NULL,
  userid VARCHAR(64) DEFAULT '',
  customer_name VARCHAR(120) DEFAULT '',
  months INT NOT NULL DEFAULT 1,
  connections INT NOT NULL DEFAULT 1,
  credits_used DECIMAL(10,2) NOT NULL DEFAULT 0.00,
  amount DECIMAL(10,2) NOT NULL DEFAULT 0.00,
  method VARCHAR(32) DEFAULT '',
  source VARCHAR(32) DEFAULT 'manual',
  notes VARCHAR(255) DEFAULT '',
  actor VARCHAR(64) DEFAULT '',
  created_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_finance_entry_date (entry_date),
  KEY idx_finance_type_date (entry_type, entry_date)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
