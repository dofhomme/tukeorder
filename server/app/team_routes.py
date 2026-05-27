"""团队 API：老板注册成员、同步商品/店铺、订单上传与权限过滤。"""
import json
import uuid
from datetime import datetime
from functools import wraps

from flask import jsonify, request
from werkzeug.security import generate_password_hash

from .db import get_conn

_shop_logo_column_ready = False
_order_fulfillment_ready = False
_return_packages_ready = False
_user_prices_ready = False
_stock_movements_ready = False


def _ensure_return_packages_table():
    """线上库自动建表 / 补字段（兼容未跑 017 migration 的部署）。"""
    global _return_packages_ready
    if _return_packages_ready:
        return
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            cur.execute(
                '''SELECT COUNT(*) AS c FROM information_schema.tables
                   WHERE table_schema = DATABASE()
                     AND table_name = 'team_return_packages' ''',
            )
            if not cur.fetchone()['c']:
                cur.execute(
                    '''CREATE TABLE team_return_packages (
                        id                  BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
                        owner_user_id       BIGINT UNSIGNED NOT NULL,
                        cloud_uid           VARCHAR(64) NOT NULL,
                        creator_user_id     BIGINT UNSIGNED NULL,
                        creator_phone       VARCHAR(20) NULL,
                        creator_name        VARCHAR(64) NULL,
                        tracking_no         VARCHAR(128) NOT NULL,
                        carrier             VARCHAR(64)  NULL,
                        package_count       INT NOT NULL DEFAULT 1,
                        items_json          MEDIUMTEXT   NULL,
                        remark              VARCHAR(500) NULL,
                        is_handled          TINYINT NOT NULL DEFAULT 0,
                        handled_at          DATETIME NULL,
                        client_created_at   DATETIME NULL,
                        client_updated_at   DATETIME NULL,
                        deleted_at          DATETIME NULL,
                        created_at          DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
                        updated_at          DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
                        UNIQUE KEY uk_owner_uid (owner_user_id, cloud_uid),
                        KEY idx_owner_created (owner_user_id, deleted_at, created_at),
                        KEY idx_creator (creator_user_id),
                        CONSTRAINT fk_team_rp_owner FOREIGN KEY (owner_user_id) REFERENCES users(id) ON DELETE CASCADE
                       ) ENGINE=InnoDB COMMENT='团队退包登记（成员共享）' ''',
                )
    finally:
        conn.close()
    _return_packages_ready = True


def _ensure_order_fulfillment_columns():
    """线上库自动补订单履约字段（兼容旧表结构）。"""
    global _order_fulfillment_ready
    if _order_fulfillment_ready:
        return
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            cur.execute(
                '''SELECT COUNT(*) AS c FROM information_schema.columns
                   WHERE table_schema = DATABASE()
                     AND table_name = 'team_orders'
                     AND column_name = 'is_paid' ''',
            )
            if not cur.fetchone()['c']:
                cur.execute(
                    '''ALTER TABLE team_orders
                       ADD COLUMN is_paid TINYINT NOT NULL DEFAULT 0 AFTER items_json,
                       ADD COLUMN is_shipped TINYINT NOT NULL DEFAULT 0 AFTER is_paid,
                       ADD COLUMN is_delivered TINYINT NOT NULL DEFAULT 0 AFTER is_shipped,
                       ADD COLUMN tracking_nos TEXT NULL AFTER is_delivered,
                       ADD COLUMN delivery_photo_base64 MEDIUMTEXT NULL AFTER tracking_nos,
                       ADD COLUMN fulfillment_updated_at DATETIME NULL AFTER delivery_photo_base64''',
                )
            # 退单语义列：单独检测，兼容已经跑过履约迁移但还没有退单列的部署
            cur.execute(
                '''SELECT COUNT(*) AS c FROM information_schema.columns
                   WHERE table_schema = DATABASE()
                     AND table_name = 'team_orders'
                     AND column_name = 'is_return' ''',
            )
            if not cur.fetchone()['c']:
                cur.execute(
                    '''ALTER TABLE team_orders
                       ADD COLUMN is_return TINYINT NOT NULL DEFAULT 0
                         COMMENT '是否退单' AFTER fulfillment_updated_at,
                       ADD COLUMN return_for_date DATETIME NULL
                         COMMENT '退单回填的目标日期' AFTER is_return''',
                )
    finally:
        conn.close()
    _order_fulfillment_ready = True


def _ensure_user_prices_table():
    """线上库自动建 team_user_product_prices 表（个人历史价跨设备同步）。

    设计：
    - 按 user_id 隔离（同一手机号在多设备登录会看到同一份记忆价）。
    - 强 PK = (user_id, product_code)，与本地 user_product_prices 等价。
    - owner_user_id 仅用于按团队删除（用户被踢出团队时清理）。
    """
    global _user_prices_ready
    if _user_prices_ready:
        return
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            cur.execute(
                '''SELECT COUNT(*) AS c FROM information_schema.tables
                   WHERE table_schema = DATABASE()
                     AND table_name = 'team_user_product_prices' ''',
            )
            if not cur.fetchone()['c']:
                cur.execute(
                    '''CREATE TABLE team_user_product_prices (
                        id              BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
                        owner_user_id   BIGINT UNSIGNED NOT NULL,
                        user_id         BIGINT UNSIGNED NOT NULL,
                        product_code    VARCHAR(64) NOT NULL,
                        price           DECIMAL(14,4) NOT NULL,
                        client_updated_at DATETIME NULL,
                        created_at      DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
                        updated_at      DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
                        UNIQUE KEY uk_user_code (user_id, product_code),
                        KEY idx_owner_user (owner_user_id, user_id),
                        CONSTRAINT fk_tupp_owner FOREIGN KEY (owner_user_id) REFERENCES users(id) ON DELETE CASCADE,
                        CONSTRAINT fk_tupp_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
                       ) ENGINE=InnoDB COMMENT='个人客户历史价（按 user_id 隔离）' ''',
                )
    finally:
        conn.close()
    _user_prices_ready = True


def _ensure_stock_movements_table():
    """线上库自动建 team_stock_movements 表（库存流水团队共享、只追加）。

    设计：
    - 按 owner_user_id 团队隔离；同团队全部成员可见。
    - cloud_uid 唯一索引：客户端按 UUID 幂等推送，重复 INSERT 被忽略。
    - 不允许 UPDATE / DELETE：流水是历史审计数据；如需冲销请追加新流水。
    """
    global _stock_movements_ready
    if _stock_movements_ready:
        return
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            cur.execute(
                '''SELECT COUNT(*) AS c FROM information_schema.tables
                   WHERE table_schema = DATABASE()
                     AND table_name = 'team_stock_movements' ''',
            )
            if not cur.fetchone()['c']:
                cur.execute(
                    '''CREATE TABLE team_stock_movements (
                        id                  BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
                        owner_user_id       BIGINT UNSIGNED NOT NULL,
                        cloud_uid           VARCHAR(64) NOT NULL,
                        creator_user_id     BIGINT UNSIGNED NULL,
                        creator_phone       VARCHAR(20)  NULL,
                        creator_name        VARCHAR(64)  NULL,
                        product_code        VARCHAR(64)  NOT NULL,
                        product_name        VARCHAR(255) NOT NULL,
                        movement_type       VARCHAR(32)  NOT NULL,
                        quantity            INT NOT NULL,
                        stock_before        INT NULL,
                        stock_after         INT NULL,
                        remark              VARCHAR(500) NULL,
                        order_no            VARCHAR(64)  NULL,
                        client_created_at   DATETIME NULL,
                        created_at          DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
                        UNIQUE KEY uk_owner_uid (owner_user_id, cloud_uid),
                        KEY idx_owner_created (owner_user_id, client_created_at),
                        KEY idx_owner_order (owner_user_id, order_no),
                        CONSTRAINT fk_tsm_owner FOREIGN KEY (owner_user_id) REFERENCES users(id) ON DELETE CASCADE
                       ) ENGINE=InnoDB COMMENT='库存流水（团队共享，只追加）' ''',
                )
    finally:
        conn.close()
    _stock_movements_ready = True


def _ensure_shop_logo_column():
    """线上库自动补 logo_base64 列（兼容旧表结构）。"""
    global _shop_logo_column_ready
    if _shop_logo_column_ready:
        return
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            cur.execute(
                '''SELECT COUNT(*) AS c FROM information_schema.columns
                   WHERE table_schema = DATABASE()
                     AND table_name = 'team_shop_settings'
                     AND column_name = 'logo_base64' ''',
            )
            if not cur.fetchone()['c']:
                cur.execute(
                    '''ALTER TABLE team_shop_settings
                       ADD COLUMN logo_base64 MEDIUMTEXT NULL
                       COMMENT '店铺 Logo Base64' AFTER footer''',
                )
    finally:
        conn.close()
    _shop_logo_column_ready = True


def _shop_payload_from_row(row):
    if not row:
        return {
            'hasShop': False,
            'shopName': '',
            'address': '',
            'phone': '',
            'footer': '',
            'hasLogo': False,
            'logoBase64': '',
        }
    logo = row.get('logo_base64') or ''
    return {
        'hasShop': True,
        'shopName': row['shop_name'],
        'address': row.get('address') or '',
        'phone': row.get('phone') or '',
        'footer': row.get('footer') or '',
        'hasLogo': bool(logo),
        'logoBase64': logo,
    }


def _is_admin_phone(phone):
    import os
    admin = os.environ.get('ADMIN_PHONE', '13429142148').strip()
    return (phone or '').strip() == admin


def _owner_team_payload(cur, user, shop):
    cur.execute(
        'SELECT COUNT(*) AS c FROM team_members WHERE owner_user_id=%s',
        (user['id'],),
    )
    member_count = cur.fetchone()['c']
    return {
        'role': 'owner',
        'userId': user['id'],
        'phone': user['phone'],
        'displayName': user.get('nickname') or user['phone'],
        'ownerUserId': user['id'],
        'ownerPhone': user['phone'],
        'ownerShopName': (shop or {}).get('shop_name') or user.get('nickname') or '',
        'memberCount': member_count,
    }


def _user_by_client_id(client_id):
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            cur.execute('SELECT * FROM users WHERE client_id=%s', (client_id,))
            return cur.fetchone()
    finally:
        conn.close()


def team_context_for_user(user):
    if not user:
        return None
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            # 管理员账号固定为老板（商铺），不作为团队成员
            if _is_admin_phone(user.get('phone')):
                cur.execute(
                    'SELECT shop_name FROM team_shop_settings WHERE owner_user_id=%s',
                    (user['id'],),
                )
                shop = cur.fetchone()
                payload = _owner_team_payload(cur, user, shop)
                payload['isAdmin'] = True
                return payload

            cur.execute(
                '''SELECT tm.*, u.phone AS owner_phone, u.nickname AS owner_nickname
                   FROM team_members tm
                   JOIN users u ON u.id = tm.owner_user_id
                   WHERE tm.member_user_id=%s LIMIT 1''',
                (user['id'],),
            )
            row = cur.fetchone()
            if row:
                cur.execute(
                    'SELECT shop_name FROM team_shop_settings WHERE owner_user_id=%s',
                    (row['owner_user_id'],),
                )
                shop = cur.fetchone()
                return {
                    'role': 'member',
                    'userId': user['id'],
                    'phone': user['phone'],
                    'displayName': row.get('display_name') or user.get('nickname') or user['phone'],
                    'ownerUserId': row['owner_user_id'],
                    'ownerPhone': row['owner_phone'],
                    'ownerShopName': (shop or {}).get('shop_name') or row.get('owner_nickname') or '',
                }
            cur.execute(
                'SELECT shop_name FROM team_shop_settings WHERE owner_user_id=%s',
                (user['id'],),
            )
            shop = cur.fetchone()
            return _owner_team_payload(cur, user, shop)
    finally:
        conn.close()


def _require_client_user(f):
    @wraps(f)
    def wrapped(*args, **kwargs):
        client_id = (request.args.get('clientId') or request.headers.get('X-Client-Id') or '').strip()
        if not client_id:
            body = request.get_json(force=True, silent=True) or {}
            client_id = (body.get('clientId') or '').strip()
        if not client_id:
            return jsonify({'code': 1, 'message': '需要 clientId', 'data': None}), 400
        user = _user_by_client_id(client_id)
        if not user:
            return jsonify({'code': 1, 'message': '请先登录', 'data': None}), 401
        ctx = team_context_for_user(user)
        return f(user, ctx, client_id, *args, **kwargs)
    return wrapped


def _owner_only(ctx, fail):
    if ctx['role'] != 'owner':
        return fail('仅老板账号可操作', http_status=403)
    return None


def validate_boss_self_register(cur, phone, client_id, role=None):
    """公开注册仅允许老板；团队成员只能由老板创建。"""
    if role and str(role).strip().lower() == 'member':
        return '成员账号只能由老板在「我的团队」中创建，不能自助注册'
    cur.execute('SELECT id FROM users WHERE phone=%s', (phone,))
    existing = cur.fetchone()
    if existing:
        cur.execute(
            'SELECT 1 FROM team_members WHERE member_user_id=%s LIMIT 1',
            (existing['id'],),
        )
        if cur.fetchone():
            return '该手机号为团队成员账号，请使用老板分配的密码登录'
        return '手机号已注册'
    cur.execute('SELECT id FROM users WHERE client_id=%s', (client_id,))
    if cur.fetchone():
        return '本机编号已绑定其他账号'
    return None


def validate_boss_create_member(cur, phone, owner_user_id):
    """老板创建成员：手机号不能已是老板或其它团队成员。"""
    if _is_admin_phone(phone):
        return '该手机号为管理员/商铺账号，不能添加为成员'
    cur.execute('SELECT id FROM users WHERE phone=%s', (phone,))
    existing = cur.fetchone()
    if not existing:
        return None
    uid = existing['id']
    if uid == owner_user_id:
        return '不能把自己添加为成员'
    cur.execute(
        'SELECT 1 FROM team_members WHERE member_user_id=%s LIMIT 1',
        (uid,),
    )
    if cur.fetchone():
        return '该账号已是团队成员'
    return '该手机号已注册为老板账号，请使用其他手机号'


def register_team_routes(app, ok, fail):
    @app.route('/api/v1/team/me')
    def team_me():
        client_id = (request.args.get('clientId') or '').strip()
        if not client_id:
            return fail('需要 clientId')
        user = _user_by_client_id(client_id)
        if not user:
            return fail('请先登录')
        return ok(team_context_for_user(user))

    @app.route('/api/v1/team/member/register', methods=['POST'])
    @_require_client_user
    def team_member_register(user, ctx, client_id):
        err = _owner_only(ctx, fail)
        if err:
            return err
        body = request.get_json(force=True, silent=True) or {}
        phone = (body.get('phone') or '').strip()
        password = body.get('password') or ''
        display_name = (body.get('displayName') or body.get('display_name') or '').strip() or None
        if len(phone) < 11:
            return fail('请输入有效手机号')
        if len(password) < 6:
            return fail('密码至少 6 位')
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                err = validate_boss_create_member(cur, phone, user['id'])
                if err:
                    return fail(err)
                member_client = str(uuid.uuid4())
                cur.execute(
                    'INSERT INTO users (phone, password_hash, client_id, nickname) VALUES (%s,%s,%s,%s)',
                    (phone, generate_password_hash(password), member_client, display_name),
                )
                cur.execute('SELECT id FROM users WHERE phone=%s', (phone,))
                member = cur.fetchone()
                cur.execute(
                    '''INSERT INTO team_members (owner_user_id, member_user_id, display_name)
                       VALUES (%s,%s,%s)''',
                    (user['id'], member['id'], display_name),
                )
        finally:
            conn.close()
        return ok({'phone': phone, 'displayName': display_name}, '成员账号已创建')

    @app.route('/api/v1/team/members')
    @_require_client_user
    def team_members_list(user, ctx, client_id):
        err = _owner_only(ctx, fail)
        if err:
            return err
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    '''SELECT tm.id, tm.display_name, tm.created_at,
                              u.id AS user_id, u.phone
                       FROM team_members tm
                       JOIN users u ON u.id = tm.member_user_id
                       WHERE tm.owner_user_id=%s ORDER BY tm.id DESC''',
                    (user['id'],),
                )
                rows = cur.fetchall()
        finally:
            conn.close()
        return ok([
            {
                'id': r['id'],
                'userId': r['user_id'],
                'phone': r['phone'],
                'displayName': r.get('display_name') or r['phone'],
                'joinedAt': r['created_at'].isoformat() if r.get('created_at') else None,
            }
            for r in rows
        ])

    @app.route('/api/v1/team/members/<int:member_row_id>', methods=['DELETE'])
    @_require_client_user
    def team_member_remove(user, ctx, client_id, member_row_id):
        err = _owner_only(ctx, fail)
        if err:
            return err
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    '''SELECT tm.* FROM team_members tm
                       WHERE tm.id=%s AND tm.owner_user_id=%s''',
                    (member_row_id, user['id']),
                )
                row = cur.fetchone()
                if not row:
                    return fail('成员不存在')
                cur.execute('DELETE FROM team_members WHERE id=%s', (member_row_id,))
                cur.execute('DELETE FROM users WHERE id=%s', (row['member_user_id'],))
        finally:
            conn.close()
        return ok({'id': member_row_id}, '已移除成员')

    @app.route('/api/v1/team/member/name', methods=['PUT'])
    @_require_client_user
    def team_member_rename(user, ctx, client_id):
        if ctx['role'] != 'member':
            return fail('仅团队成员可修改自己的显示名')
        body = request.get_json(force=True, silent=True) or {}
        name = (body.get('displayName') or body.get('display_name') or '').strip()
        if not name:
            return fail('名称不能为空')
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    'UPDATE team_members SET display_name=%s WHERE member_user_id=%s',
                    (name, user['id']),
                )
                cur.execute('UPDATE users SET nickname=%s WHERE id=%s', (name, user['id']))
        finally:
            conn.close()
        return ok({'displayName': name}, '已更新')

    @app.route('/api/v1/team/catalog/upload', methods=['POST'])
    @_require_client_user
    def team_catalog_upload(user, ctx, client_id):
        err = _owner_only(ctx, fail)
        if err:
            return err
        body = request.get_json(force=True, silent=True) or {}
        items = body.get('products') or body.get('list') or []
        if not isinstance(items, list):
            return fail('需要 products 数组')
        if len(items) > 5000:
            return fail('单次最多上传 5000 个商品')
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                cur.execute('DELETE FROM team_products WHERE owner_user_id=%s', (user['id'],))
                count = 0
                for it in items:
                    if not isinstance(it, dict):
                        continue
                    code = (it.get('code') or it.get('货号') or '').strip()
                    if not code:
                        continue
                    name = (it.get('name') or it.get('品名') or code).strip()
                    price = float(it.get('price') or it.get('批价') or 0)
                    cost_raw = it.get('cost')
                    cost = float(cost_raw) if cost_raw is not None else None
                    cur.execute(
                        '''INSERT INTO team_products
                           (owner_user_id, code, name, spec, unit, price, cost, category, stock, barcode, remark)
                           VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)''',
                        (
                            user['id'], code, name,
                            it.get('spec'), it.get('unit'), price, cost,
                            it.get('category'), it.get('stock'),
                            it.get('barcode'), it.get('remark'),
                        ),
                    )
                    count += 1
        finally:
            conn.close()
        return ok({'count': count}, f'已上传 {count} 个商品')

    @app.route('/api/v1/team/catalog')
    @_require_client_user
    def team_catalog_pull(user, ctx, client_id):
        owner_id = ctx['ownerUserId']
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    '''SELECT code, name, spec, unit, price, cost, category, stock, barcode, remark
                       FROM team_products WHERE owner_user_id=%s ORDER BY code''',
                    (owner_id,),
                )
                rows = cur.fetchall()
        finally:
            conn.close()
        return ok([
            {
                'code': r['code'],
                'name': r['name'],
                'spec': r.get('spec'),
                'unit': r.get('unit'),
                'price': float(r['price']),
                'cost': float(r['cost']) if r.get('cost') is not None else None,
                'category': r.get('category'),
                'stock': r.get('stock'),
                'barcode': r.get('barcode'),
                'remark': r.get('remark'),
            }
            for r in rows
        ])

    @app.route('/api/v1/team/categories/upload', methods=['POST'])
    @_require_client_user
    def team_categories_upload(user, ctx, client_id):
        err = _owner_only(ctx, fail)
        if err:
            return err
        body = request.get_json(force=True, silent=True) or {}
        items = body.get('categories') or body.get('list') or []
        if not isinstance(items, list):
            return fail('需要 categories 数组')
        if len(items) > 500:
            return fail('单次最多上传 500 个分类')
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    'DELETE FROM team_product_categories WHERE owner_user_id=%s',
                    (user['id'],),
                )
                count = 0
                for i, it in enumerate(items):
                    if not isinstance(it, dict):
                        continue
                    name = (it.get('name') or '').strip()
                    if not name:
                        continue
                    sort_order = int(it.get('sortOrder') or it.get('sort_order') or i)
                    cur.execute(
                        '''INSERT INTO team_product_categories
                           (owner_user_id, name, sort_order)
                           VALUES (%s,%s,%s)''',
                        (user['id'], name, sort_order),
                    )
                    count += 1
        finally:
            conn.close()
        return ok({'count': count}, f'已上传 {count} 个分类')

    @app.route('/api/v1/team/categories')
    @_require_client_user
    def team_categories_pull(user, ctx, client_id):
        owner_id = ctx['ownerUserId']
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    '''SELECT id, name, sort_order
                       FROM team_product_categories
                       WHERE owner_user_id=%s
                       ORDER BY sort_order, name''',
                    (owner_id,),
                )
                rows = cur.fetchall()
        finally:
            conn.close()
        return ok([
            {
                'id': r['id'],
                'name': r['name'],
                'sortOrder': r.get('sort_order') or 0,
            }
            for r in rows
        ])

    @app.route('/api/v1/team/shop/upload', methods=['POST'])
    @_require_client_user
    def team_shop_upload(user, ctx, client_id):
        err = _owner_only(ctx, fail)
        if err:
            return err
        _ensure_shop_logo_column()
        body = request.get_json(force=True, silent=True) or {}
        shop_name = (body.get('shopName') or body.get('name') or '').strip()
        if not shop_name:
            return fail('店铺名不能为空')
        clear_logo = body.get('clearLogo') is True
        logo_base64 = body.get('logoBase64')
        update_logo = clear_logo or (
            logo_base64 is not None and str(logo_base64).strip()
        )
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    '''INSERT INTO team_shop_settings
                       (owner_user_id, shop_name, address, phone, footer)
                       VALUES (%s,%s,%s,%s,%s)
                       ON DUPLICATE KEY UPDATE
                         shop_name=VALUES(shop_name),
                         address=VALUES(address),
                         phone=VALUES(phone),
                         footer=VALUES(footer)''',
                    (
                        user['id'], shop_name,
                        body.get('address'), body.get('phone'), body.get('footer'),
                    ),
                )
                if update_logo:
                    logo_val = None if clear_logo else str(logo_base64).strip()
                    cur.execute(
                        '''UPDATE team_shop_settings
                           SET logo_base64=%s WHERE owner_user_id=%s''',
                        (logo_val, user['id']),
                    )
        finally:
            conn.close()
        has_logo = False
        if not clear_logo and logo_base64:
            has_logo = True
        elif not update_logo:
            conn2 = get_conn()
            try:
                with conn2.cursor() as cur:
                    cur.execute(
                        'SELECT logo_base64 FROM team_shop_settings WHERE owner_user_id=%s',
                        (user['id'],),
                    )
                    row = cur.fetchone()
                    has_logo = bool((row or {}).get('logo_base64'))
            finally:
                conn2.close()
        return ok({'shopName': shop_name, 'hasLogo': has_logo}, '店铺设置已上传')

    @app.route('/api/v1/team/shop')
    @_require_client_user
    def team_shop_pull(user, ctx, client_id):
        _ensure_shop_logo_column()
        owner_id = ctx['ownerUserId']
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    'SELECT * FROM team_shop_settings WHERE owner_user_id=%s',
                    (owner_id,),
                )
                row = cur.fetchone()
        finally:
            conn.close()
        return ok(_shop_payload_from_row(row))

    @app.route('/api/v1/team/orders', methods=['POST'])
    @_require_client_user
    def team_order_upload(user, ctx, client_id):
        _ensure_order_fulfillment_columns()
        body = request.get_json(force=True, silent=True) or {}
        order_no = (body.get('orderNo') or '').strip()
        if not order_no:
            return fail('需要 orderNo')
        owner_id = ctx['ownerUserId']
        items = body.get('items') or []
        is_paid = 1 if body.get('isPaid') in (True, 1, '1', 'true') else 0
        is_shipped = 1 if body.get('isShipped') in (True, 1, '1', 'true') else 0
        is_delivered = 1 if body.get('isDelivered') in (True, 1, '1', 'true') else 0
        is_return = 1 if body.get('isReturn') in (True, 1, '1', 'true') else 0
        return_for_date = body.get('returnForDate')
        if return_for_date is not None:
            s = str(return_for_date).strip()
            return_for_date = s if s else None
        tracking_nos = body.get('trackingNos')
        if tracking_nos is not None and not isinstance(tracking_nos, str):
            tracking_nos = json.dumps(tracking_nos, ensure_ascii=False)
        delivery_b64 = body.get('deliveryPhotoBase64')
        if delivery_b64 is not None:
            delivery_b64 = str(delivery_b64).strip() or None
        clear_photo = body.get('clearDeliveryPhoto') is True
        now = datetime.utcnow().strftime('%Y-%m-%d %H:%M:%S')
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    '''INSERT INTO team_orders
                       (owner_user_id, creator_user_id, creator_phone, creator_name,
                        order_no, customer_name, customer_phone, remark,
                        total_amount, total_quantity, items_json,
                        is_paid, is_shipped, is_delivered, tracking_nos,
                        delivery_photo_base64, fulfillment_updated_at,
                        is_return, return_for_date, created_at)
                       VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)
                       ON DUPLICATE KEY UPDATE
                         customer_name=VALUES(customer_name),
                         customer_phone=VALUES(customer_phone),
                         remark=VALUES(remark),
                         total_amount=VALUES(total_amount),
                         total_quantity=VALUES(total_quantity),
                         items_json=VALUES(items_json),
                         is_paid=VALUES(is_paid),
                         is_shipped=VALUES(is_shipped),
                         is_delivered=VALUES(is_delivered),
                         tracking_nos=VALUES(tracking_nos),
                         delivery_photo_base64=IF(%s, NULL, COALESCE(VALUES(delivery_photo_base64), delivery_photo_base64)),
                         fulfillment_updated_at=VALUES(fulfillment_updated_at),
                         is_return=VALUES(is_return),
                         return_for_date=VALUES(return_for_date)''',
                    (
                        owner_id, user['id'], user['phone'], ctx.get('displayName'),
                        order_no,
                        body.get('customerName'), body.get('customerPhone'), body.get('remark'),
                        float(body.get('totalAmount') or 0),
                        int(body.get('totalQuantity') or 0),
                        json.dumps(items, ensure_ascii=False),
                        is_paid, is_shipped, is_delivered, tracking_nos,
                        None if clear_photo else delivery_b64,
                        now,
                        is_return, return_for_date,
                        body.get('createdAt') or now,
                        1 if clear_photo else 0,
                    ),
                )
        finally:
            conn.close()
        return ok({'orderNo': order_no}, '订单已同步')

    def _team_order_row(r, full=False):
        payload = {
            'id': r['id'],
            'orderNo': r['order_no'],
            'creatorUserId': r['creator_user_id'],
            'creatorPhone': r.get('creator_phone'),
            'creatorName': r.get('creator_name'),
            'customerName': r.get('customer_name'),
            'customerPhone': r.get('customer_phone'),
            'remark': r.get('remark'),
            'totalAmount': float(r['total_amount']),
            'totalQuantity': r['total_quantity'],
            'createdAt': r['created_at'].isoformat() if r.get('created_at') else None,
            'isPaid': bool(r.get('is_paid')),
            'isShipped': bool(r.get('is_shipped')),
            'isDelivered': bool(r.get('is_delivered')),
            'trackingNos': r.get('tracking_nos'),
            'hasDeliveryPhoto': bool(r.get('delivery_photo_base64')),
            'fulfillmentUpdatedAt': r['fulfillment_updated_at'].isoformat()
            if r.get('fulfillment_updated_at') else None,
            'isReturn': bool(r.get('is_return')),
            'returnForDate': r['return_for_date'].isoformat()
            if r.get('return_for_date') else None,
        }
        if full:
            raw = r.get('items_json')
            if isinstance(raw, str):
                try:
                    payload['items'] = json.loads(raw) if raw else []
                except json.JSONDecodeError:
                    payload['items'] = []
            elif isinstance(raw, (list, dict)):
                payload['items'] = raw if isinstance(raw, list) else []
            else:
                payload['items'] = []
            b64 = r.get('delivery_photo_base64')
            if b64:
                payload['deliveryPhotoBase64'] = b64
        return payload

    @app.route('/api/v1/team/orders')
    @_require_client_user
    def team_orders_list(user, ctx, client_id):
        _ensure_order_fulfillment_columns()
        owner_id = ctx['ownerUserId']
        full = (request.args.get('full') or '').strip() in ('1', 'true', 'yes')
        # 分页：默认每页 500 条；最大允许 1000；offset 用于客户端循环拉取
        try:
            limit = int(request.args.get('limit') or 500)
        except (TypeError, ValueError):
            limit = 500
        try:
            offset = int(request.args.get('offset') or 0)
        except (TypeError, ValueError):
            offset = 0
        if limit <= 0:
            limit = 500
        if limit > 1000:
            limit = 1000
        if offset < 0:
            offset = 0
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                if ctx['role'] == 'member':
                    cur.execute(
                        '''SELECT * FROM team_orders
                           WHERE owner_user_id=%s AND creator_user_id=%s
                           ORDER BY created_at DESC
                           LIMIT %s OFFSET %s''',
                        (owner_id, user['id'], limit, offset),
                    )
                else:
                    cur.execute(
                        '''SELECT * FROM team_orders WHERE owner_user_id=%s
                           ORDER BY created_at DESC
                           LIMIT %s OFFSET %s''',
                        (owner_id, limit, offset),
                    )
                rows = cur.fetchall()
        finally:
            conn.close()
        return ok([_team_order_row(r, full=full) for r in rows])

    @app.route('/api/v1/team/orders/delete', methods=['POST'])
    @_require_client_user
    def team_order_delete_by_no(user, ctx, client_id):
        """按单号删除云端订单（App 本地删除后同步）。"""
        body = request.get_json(force=True, silent=True) or {}
        order_no = (body.get('orderNo') or body.get('order_no') or '').strip()
        if not order_no:
            return fail('需要 orderNo')
        owner_id = ctx['ownerUserId']
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    '''SELECT * FROM team_orders
                       WHERE owner_user_id=%s AND order_no=%s''',
                    (owner_id, order_no),
                )
                row = cur.fetchone()
                if not row:
                    return ok({'orderNo': order_no}, '订单不存在或已删除')
                if ctx['role'] == 'member' and row['creator_user_id'] != user['id']:
                    return fail('只能删除自己的开单记录', http_status=403)
                cur.execute('DELETE FROM team_orders WHERE id=%s', (row['id'],))
        finally:
            conn.close()
        return ok({'orderNo': order_no}, '已删除')

    @app.route('/api/v1/team/maintenance/purge-empty-customer-orders',
               methods=['POST'])
    @_require_client_user
    def team_maintenance_purge_empty_customer_orders(user, ctx, client_id):
        """老板一键清理「客户名为空」的所有订单（含明细）。

        判定 customer_name IS NULL 或 TRIM=''；不区分软删/正常。
        仅 owner 可调用，避免员工误触清掉全店历史。
        """
        err = _owner_only(ctx, fail)
        if err:
            return err
        owner_id = ctx['ownerUserId']
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    '''SELECT id FROM team_orders
                       WHERE owner_user_id=%s
                         AND (customer_name IS NULL OR TRIM(customer_name)='')
                    ''',
                    (owner_id,),
                )
                ids = [r['id'] for r in cur.fetchall()]
                if not ids:
                    return ok({'purged': 0}, '没有需要清理的脏单')
                placeholders = ','.join(['%s'] * len(ids))
                # team_orders 的明细以 items_json 字段方式内联存储，所以
                # 一次 DELETE 即可同时清掉。如果未来拆出明细表，记得在
                # 这里追加级联清理。
                cur.execute(
                    f'DELETE FROM team_orders WHERE id IN ({placeholders})',
                    ids,
                )
                purged = cur.rowcount
        finally:
            conn.close()
        return ok({'purged': purged}, f'已清理 {purged} 条脏单')

    @app.route('/api/v1/team/orders/<int:order_id>', methods=['DELETE'])
    @_require_client_user
    def team_order_delete(user, ctx, client_id, order_id):
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                cur.execute('SELECT * FROM team_orders WHERE id=%s', (order_id,))
                row = cur.fetchone()
                if not row:
                    return fail('订单不存在')
                if ctx['role'] == 'member' and row['creator_user_id'] != user['id']:
                    return fail('只能删除自己的开单记录', http_status=403)
                if ctx['role'] == 'owner' and row['owner_user_id'] != user['id']:
                    return fail('无权删除')
                cur.execute('DELETE FROM team_orders WHERE id=%s', (order_id,))
        finally:
            conn.close()
        return ok({'id': order_id}, '已删除')

    @app.route('/api/v1/team/prefs', methods=['GET'])
    @_require_client_user
    def team_prefs_pull(user, ctx, client_id):
        owner_id = ctx['ownerUserId']
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    'SELECT prefs_json FROM team_app_prefs WHERE owner_user_id=%s',
                    (owner_id,),
                )
                row = cur.fetchone()
        finally:
            conn.close()
        if not row or not row.get('prefs_json'):
            return ok({'hasPrefs': False, 'prefs': {}})
        try:
            prefs = json.loads(row['prefs_json'])
            if not isinstance(prefs, dict):
                prefs = {}
        except Exception:
            prefs = {}
        return ok({'hasPrefs': bool(prefs), 'prefs': prefs})

    @app.route('/api/v1/team/prefs', methods=['POST'])
    @_require_client_user
    def team_prefs_upload(user, ctx, client_id):
        err = _owner_only(ctx, fail)
        if err:
            return err
        body = request.get_json(force=True, silent=True) or {}
        prefs = body.get('prefs')
        if not isinstance(prefs, dict):
            return fail('需要 prefs 对象')
        raw = json.dumps(prefs, ensure_ascii=False)
        if len(raw) > 2_000_000:
            return fail('设置数据过大')
        owner_id = ctx['ownerUserId']
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    '''INSERT INTO team_app_prefs (owner_user_id, prefs_json)
                       VALUES (%s,%s)
                       ON DUPLICATE KEY UPDATE prefs_json=VALUES(prefs_json), updated_at=NOW()''',
                    (owner_id, raw),
                )
        finally:
            conn.close()
        return ok({'saved': True}, '设置已备份到云端')

    @app.route('/api/v1/team/customers/upload', methods=['POST'])
    @_require_client_user
    def team_customers_upload(user, ctx, client_id):
        """同步客户名册（团队共享数据，员工与老板都能调）。

        客户是日常业务的核心实体（增/改/删都发生在前台），如果还是套
        `_owner_only(prefs)` 那员工那侧的客户变更永远不上云，多端立刻
        出现"两份不同的客户列表"。这里把 customers 单独拆出一个端点，
        服务端按 owner_user_id 维度合并到 team_app_prefs.prefs_json 的
        customers 字段，其它老板设置（打印模板、店铺资料）保持不变。
        """
        body = request.get_json(force=True, silent=True) or {}
        customers = body.get('customers')
        if not isinstance(customers, list):
            return fail('需要 customers 数组')
        if len(customers) > 50_000:
            return fail('客户数量过多，单次最多 5 万条')
        # 序列化前先做最小校验：每条至少有 id + name
        cleaned = []
        for c in customers:
            if not isinstance(c, dict):
                continue
            cid = (c.get('id') or '').strip() if isinstance(c.get('id'), str) else c.get('id')
            if not cid:
                continue
            cleaned.append(c)
        owner_id = ctx['ownerUserId']
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    'SELECT prefs_json FROM team_app_prefs WHERE owner_user_id=%s',
                    (owner_id,),
                )
                row = cur.fetchone()
                base = {}
                if row and row.get('prefs_json'):
                    try:
                        loaded = json.loads(row['prefs_json'])
                        if isinstance(loaded, dict):
                            base = loaded
                    except Exception:
                        base = {}
                base['customers'] = cleaned
                raw = json.dumps(base, ensure_ascii=False)
                if len(raw) > 2_000_000:
                    return fail('客户/设置数据过大，请联系客服')
                cur.execute(
                    '''INSERT INTO team_app_prefs (owner_user_id, prefs_json)
                       VALUES (%s,%s)
                       ON DUPLICATE KEY UPDATE prefs_json=VALUES(prefs_json), updated_at=NOW()''',
                    (owner_id, raw),
                )
        finally:
            conn.close()
        return ok({'count': len(cleaned)}, f'已同步 {len(cleaned)} 位客户')

    # ============================================================
    # 退包登记同步（V1.0.43+）：团队共享数据
    # - POST   /api/v1/team/return-packages         按 cloud_uid upsert
    # - GET    /api/v1/team/return-packages         拉所有未硬删的（含软删）
    # - POST   /api/v1/team/return-packages/delete  按 cloud_uid 硬删
    # ============================================================

    def _parse_client_dt(raw):
        """把客户端传来的 ISO 时间字符串转成 MySQL 友好的 'YYYY-MM-DD HH:MM:SS'。"""
        if not raw:
            return None
        s = str(raw).strip()
        if not s:
            return None
        try:
            # 兼容 '2026-05-27T14:30:22.123456' / '2026-05-27 14:30:22' / 带 Z
            cleaned = s.replace('Z', '').replace('T', ' ')
            if '.' in cleaned:
                cleaned = cleaned.split('.', 1)[0]
            dt = datetime.strptime(cleaned[:19], '%Y-%m-%d %H:%M:%S')
            return dt.strftime('%Y-%m-%d %H:%M:%S')
        except Exception:
            return None

    def _return_package_row(r):
        items_raw = r.get('items_json')
        if isinstance(items_raw, str) and items_raw:
            try:
                items = json.loads(items_raw)
                if not isinstance(items, list):
                    items = []
            except json.JSONDecodeError:
                items = []
        elif isinstance(items_raw, list):
            items = items_raw
        else:
            items = []

        def _iso(v):
            return v.isoformat() if v else None

        return {
            'id': r['id'],
            'cloudUid': r['cloud_uid'],
            'trackingNo': r['tracking_no'],
            'carrier': r.get('carrier'),
            'packageCount': r.get('package_count') or 1,
            'items': items,
            'remark': r.get('remark'),
            'isHandled': bool(r.get('is_handled')),
            'handledAt': _iso(r.get('handled_at')),
            'creatorUserId': r.get('creator_user_id'),
            'creatorPhone': r.get('creator_phone'),
            'creatorName': r.get('creator_name'),
            'createdAt': _iso(r.get('client_created_at') or r.get('created_at')),
            'updatedAt': _iso(r.get('client_updated_at') or r.get('updated_at')),
            'deletedAt': _iso(r.get('deleted_at')),
        }

    @app.route('/api/v1/team/return-packages', methods=['POST'])
    @_require_client_user
    def team_return_package_upload(user, ctx, client_id):
        _ensure_return_packages_table()
        body = request.get_json(force=True, silent=True) or {}
        cloud_uid = (body.get('cloudUid') or body.get('cloud_uid') or '').strip()
        if not cloud_uid:
            return fail('需要 cloudUid')
        tracking_no = (body.get('trackingNo') or body.get('tracking_no') or '').strip()
        if not tracking_no:
            return fail('快递单号不能为空')
        owner_id = ctx['ownerUserId']

        items = body.get('items') or []
        if not isinstance(items, list):
            items = []
        items_json = json.dumps(items, ensure_ascii=False)
        if len(items_json) > 500_000:
            return fail('退包明细过大')

        carrier = body.get('carrier')
        carrier = carrier.strip() if isinstance(carrier, str) and carrier.strip() else None
        remark = body.get('remark')
        remark = remark.strip() if isinstance(remark, str) and remark.strip() else None
        try:
            package_count = int(body.get('packageCount') or 1)
        except (TypeError, ValueError):
            package_count = 1
        package_count = max(1, min(package_count, 9999))

        is_handled = 1 if body.get('isHandled') in (True, 1, '1', 'true')
            or body.get('is_handled') in (True, 1, '1', 'true') else 0
        handled_at = _parse_client_dt(
            body.get('handledAt') or body.get('handled_at')
        )
        client_created = _parse_client_dt(body.get('createdAt'))
        client_updated = _parse_client_dt(body.get('updatedAt'))
        deleted_at = _parse_client_dt(body.get('deletedAt'))

        conn = get_conn()
        try:
            with conn.cursor() as cur:
                # 首次 upsert 时记下创建人；后续 update 不动 creator_*
                cur.execute(
                    '''INSERT INTO team_return_packages
                       (owner_user_id, cloud_uid,
                        creator_user_id, creator_phone, creator_name,
                        tracking_no, carrier, package_count, items_json, remark,
                        is_handled, handled_at,
                        client_created_at, client_updated_at, deleted_at)
                       VALUES (%s,%s, %s,%s,%s, %s,%s,%s,%s,%s, %s,%s, %s,%s,%s)
                       ON DUPLICATE KEY UPDATE
                         tracking_no=VALUES(tracking_no),
                         carrier=VALUES(carrier),
                         package_count=VALUES(package_count),
                         items_json=VALUES(items_json),
                         remark=VALUES(remark),
                         is_handled=VALUES(is_handled),
                         handled_at=VALUES(handled_at),
                         client_updated_at=VALUES(client_updated_at),
                         deleted_at=VALUES(deleted_at)''',
                    (
                        owner_id, cloud_uid,
                        user['id'], user['phone'], ctx.get('displayName'),
                        tracking_no, carrier, package_count, items_json, remark,
                        is_handled, handled_at,
                        client_created, client_updated, deleted_at,
                    ),
                )
        finally:
            conn.close()
        return ok({'cloudUid': cloud_uid}, '退包登记已同步')

    @app.route('/api/v1/team/return-packages')
    @_require_client_user
    def team_return_packages_list(user, ctx, client_id):
        _ensure_return_packages_table()
        owner_id = ctx['ownerUserId']
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                # 团队共享：成员与老板都能看全部
                # 返回含 deleted_at（软删字段）让客户端同步软删状态
                cur.execute(
                    '''SELECT * FROM team_return_packages
                       WHERE owner_user_id=%s
                       ORDER BY (deleted_at IS NULL) DESC,
                                COALESCE(client_updated_at, updated_at) DESC
                       LIMIT 2000''',
                    (owner_id,),
                )
                rows = cur.fetchall()
        finally:
            conn.close()
        return ok([_return_package_row(r) for r in rows])

    # ============================================================
    # 个人客户历史价同步（V1.0.45+）
    # - POST /api/v1/team/user-prices  body: { clientId, prices: [...] }
    # - GET  /api/v1/team/user-prices?clientId=xxx  返回当前用户的所有历史价
    # 按 user['id'] 强隔离：员工不会看到老板或同事的记忆价
    # ============================================================

    @app.route('/api/v1/team/user-prices', methods=['POST'])
    @_require_client_user
    def team_user_prices_upload(user, ctx, client_id):
        _ensure_user_prices_table()
        body = request.get_json(force=True, silent=True) or {}
        prices = body.get('prices')
        if not isinstance(prices, list):
            return fail('需要 prices 数组')
        owner_id = ctx['ownerUserId']
        saved = 0
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                for item in prices:
                    if not isinstance(item, dict):
                        continue
                    code = (item.get('productCode') or item.get('product_code') or '').strip()
                    if not code:
                        continue
                    try:
                        price = float(item.get('price'))
                    except (TypeError, ValueError):
                        continue
                    client_upd = _parse_client_dt(item.get('updatedAt') or item.get('updated_at'))
                    cur.execute(
                        '''INSERT INTO team_user_product_prices
                           (owner_user_id, user_id, product_code, price, client_updated_at)
                           VALUES (%s,%s,%s,%s,%s)
                           ON DUPLICATE KEY UPDATE
                             owner_user_id=VALUES(owner_user_id),
                             price=VALUES(price),
                             client_updated_at=VALUES(client_updated_at)''',
                        (owner_id, user['id'], code, price, client_upd),
                    )
                    saved += 1
        finally:
            conn.close()
        return ok({'saved': saved}, '历史价已同步')

    @app.route('/api/v1/team/user-prices')
    @_require_client_user
    def team_user_prices_list(user, ctx, client_id):
        _ensure_user_prices_table()
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    '''SELECT product_code, price, client_updated_at, updated_at
                       FROM team_user_product_prices
                       WHERE user_id=%s
                       ORDER BY COALESCE(client_updated_at, updated_at) DESC
                       LIMIT 5000''',
                    (user['id'],),
                )
                rows = cur.fetchall()
        finally:
            conn.close()
        result = []
        for r in rows:
            ts = r.get('client_updated_at') or r.get('updated_at')
            result.append({
                'productCode': r['product_code'],
                'price': float(r['price']),
                'updatedAt': ts.isoformat() if ts else None,
            })
        return ok(result)

    # ============================================================
    # 库存流水同步（V1.0.46+）
    # - POST /api/v1/team/stock-movements  body: { clientId, movements: [...] }
    # - GET  /api/v1/team/stock-movements?clientId=xxx&limit=2000
    # 团队共享，按 owner_user_id 隔离；客户端按 cloud_uid 幂等推送。
    # 流水仅追加：服务端不暴露 DELETE / UPDATE。
    # ============================================================

    @app.route('/api/v1/team/stock-movements', methods=['POST'])
    @_require_client_user
    def team_stock_movements_upload(user, ctx, client_id):
        _ensure_stock_movements_table()
        body = request.get_json(force=True, silent=True) or {}
        movements = body.get('movements')
        if not isinstance(movements, list):
            return fail('需要 movements 数组')
        owner_id = ctx['ownerUserId']
        saved = 0
        skipped = 0
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                for item in movements:
                    if not isinstance(item, dict):
                        skipped += 1
                        continue
                    uid = (item.get('cloudUid') or item.get('cloud_uid') or '').strip()
                    if not uid:
                        skipped += 1
                        continue
                    code = (item.get('productCode') or item.get('product_code') or '').strip()
                    name = (item.get('productName') or item.get('product_name') or '').strip()
                    if not code and not name:
                        skipped += 1
                        continue
                    mv_type = (item.get('type') or '').strip()
                    if not mv_type:
                        skipped += 1
                        continue
                    try:
                        qty = int(item.get('quantity', 0))
                    except (TypeError, ValueError):
                        skipped += 1
                        continue
                    stock_before = item.get('stockBefore') if 'stockBefore' in item else item.get('stock_before')
                    stock_after = item.get('stockAfter') if 'stockAfter' in item else item.get('stock_after')
                    try:
                        stock_before = int(stock_before) if stock_before is not None else None
                    except (TypeError, ValueError):
                        stock_before = None
                    try:
                        stock_after = int(stock_after) if stock_after is not None else None
                    except (TypeError, ValueError):
                        stock_after = None
                    remark = item.get('remark')
                    order_no = item.get('orderNo') or item.get('order_no')
                    creator_uid_raw = item.get('createdByUserId') or item.get('created_by_user_id')
                    try:
                        creator_uid = int(creator_uid_raw) if creator_uid_raw is not None else None
                    except (TypeError, ValueError):
                        creator_uid = None
                    creator_phone = item.get('createdByPhone') or item.get('created_by_phone')
                    creator_name = item.get('createdByName') or item.get('created_by_name')
                    client_created = _parse_client_dt(
                        item.get('createdAt') or item.get('created_at')
                    )
                    cur.execute(
                        '''INSERT IGNORE INTO team_stock_movements
                           (owner_user_id, cloud_uid, creator_user_id, creator_phone, creator_name,
                            product_code, product_name, movement_type, quantity,
                            stock_before, stock_after, remark, order_no, client_created_at)
                           VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)''',
                        (
                            owner_id, uid, creator_uid, creator_phone, creator_name,
                            code or name, name or code, mv_type, qty,
                            stock_before, stock_after, remark, order_no, client_created,
                        ),
                    )
                    if cur.rowcount > 0:
                        saved += 1
                    else:
                        skipped += 1
        finally:
            conn.close()
        return ok({'saved': saved, 'skipped': skipped}, '库存流水已同步')

    @app.route('/api/v1/team/stock-movements')
    @_require_client_user
    def team_stock_movements_list(user, ctx, client_id):
        _ensure_stock_movements_table()
        try:
            limit = int(request.args.get('limit', 2000))
        except (TypeError, ValueError):
            limit = 2000
        limit = max(1, min(limit, 5000))
        owner_id = ctx['ownerUserId']
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    '''SELECT cloud_uid, creator_user_id, creator_phone, creator_name,
                              product_code, product_name, movement_type, quantity,
                              stock_before, stock_after, remark, order_no,
                              client_created_at, created_at
                       FROM team_stock_movements
                       WHERE owner_user_id=%s
                       ORDER BY COALESCE(client_created_at, created_at) DESC
                       LIMIT %s''',
                    (owner_id, limit),
                )
                rows = cur.fetchall()
        finally:
            conn.close()
        result = []
        for r in rows:
            ts = r.get('client_created_at') or r.get('created_at')
            result.append({
                'cloudUid': r['cloud_uid'],
                'createdByUserId': r.get('creator_user_id'),
                'createdByPhone': r.get('creator_phone'),
                'createdByName': r.get('creator_name'),
                'productCode': r['product_code'],
                'productName': r['product_name'],
                'type': r['movement_type'],
                'quantity': r['quantity'],
                'stockBefore': r.get('stock_before'),
                'stockAfter': r.get('stock_after'),
                'remark': r.get('remark'),
                'orderNo': r.get('order_no'),
                'createdAt': ts.isoformat() if ts else None,
            })
        return ok(result)

    @app.route('/api/v1/team/return-packages/delete', methods=['POST'])
    @_require_client_user
    def team_return_package_delete(user, ctx, client_id):
        _ensure_return_packages_table()
        body = request.get_json(force=True, silent=True) or {}
        cloud_uid = (body.get('cloudUid') or body.get('cloud_uid') or '').strip()
        if not cloud_uid:
            return fail('需要 cloudUid')
        owner_id = ctx['ownerUserId']
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    '''SELECT id, creator_user_id FROM team_return_packages
                       WHERE owner_user_id=%s AND cloud_uid=%s''',
                    (owner_id, cloud_uid),
                )
                row = cur.fetchone()
                if not row:
                    return ok({'cloudUid': cloud_uid}, '记录不存在或已删除')
                # 团队所有成员都能删退包（与本地权限保持一致：所有人可增改删）
                cur.execute(
                    'DELETE FROM team_return_packages WHERE id=%s',
                    (row['id'],),
                )
        finally:
            conn.close()
        return ok({'cloudUid': cloud_uid}, '已删除')


def team_payload_for_login(user):
    return team_context_for_user(user)
