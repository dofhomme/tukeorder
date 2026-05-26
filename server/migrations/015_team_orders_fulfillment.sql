-- 订单履约状态与送货照片（多端同步）
ALTER TABLE team_orders
  ADD COLUMN is_paid TINYINT NOT NULL DEFAULT 0 AFTER items_json,
  ADD COLUMN is_shipped TINYINT NOT NULL DEFAULT 0 AFTER is_paid,
  ADD COLUMN is_delivered TINYINT NOT NULL DEFAULT 0 AFTER is_shipped,
  ADD COLUMN tracking_nos TEXT NULL AFTER is_delivered,
  ADD COLUMN delivery_photo_base64 MEDIUMTEXT NULL AFTER tracking_nos,
  ADD COLUMN fulfillment_updated_at DATETIME NULL AFTER delivery_photo_base64;
