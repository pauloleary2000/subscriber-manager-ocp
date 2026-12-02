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
