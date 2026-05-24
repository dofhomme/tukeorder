import json
import os
from datetime import datetime, timedelta
from functools import wraps

from dotenv import load_dotenv
from flask import Flask, jsonify, request, send_file
from werkzeug.security import check_password_hash, generate_password_hash

from .db import get_conn
from .security import configure_cors, is_production, rate_limit
from .team_routes import (
    register_team_routes,
    team_payload_for_login,
    validate_boss_self_register,
)

load_dotenv(os.path.join(os.path.dirname(__file__), '..', '.env'))

app = Flask(__name__)
app.config['SECRET_KEY'] = os.environ.get('SECRET_KEY', 'change-me')
configure_cors(app)


def ok(data=None, message=''):
    return jsonify({'code': 0, 'message': message, 'data': data})


def fail(message, code=1, http_status=400):
    return jsonify({'code': code, 'message': message, 'data': None}), http_status


def admin_phone():
    return os.environ.get('ADMIN_PHONE', '13429142148').strip()


def is_admin_phone(phone):
    return (phone or '').strip() == admin_phone()


def require_admin(f):
    @wraps(f)
    def wrapped(*args, **kwargs):
        auth = request.headers.get('Authorization', '')
        token = os.environ.get('ADMIN_TOKEN', '')
        if not token or auth != f'Bearer {token}':
            return fail('需要管理员权限', http_status=401)
        return f(*args, **kwargs)
    return wrapped


def require_admin_app(f):
    """App 内管理员（手机号 + 本机 clientId）。"""
    @wraps(f)
    def wrapped(*args, **kwargs):
        phone = (request.headers.get('X-Admin-Phone') or '').strip()
        client_id = (request.headers.get('X-Client-Id') or '').strip()
        if not is_admin_phone(phone):
            return fail('需要管理员账号登录', http_status=403)
        user = user_by_client_id(client_id)
        if not user or user['phone'] != phone:
            return fail('管理员身份校验失败', http_status=401)
        return f(*args, **kwargs)
    return wrapped


def _serialize_stall_rows(rows):
    out = []
    for r in rows:
        item = dict(r)
        for k in ('submitted_at', 'updated_at'):
            if item.get(k) is not None:
                item[k] = item[k].isoformat()
        out.append(item)
    return out


def _upload_products_for_user(client_id, items):
    user = user_by_client_id(client_id)
    if not user:
        return None, '用户不存在'
    dedup = {}
    for it in items:
        if not isinstance(it, dict):
            continue
        code = (it.get('code') or it.get('货号') or '').strip()
        if not code:
            continue
        price_raw = it.get('price') or it.get('批价') or it.get('批发价') or 0
        try:
            price = float(str(price_raw).replace(',', ''))
        except ValueError:
            price = 0
        dedup[code] = {
            'price': price,
            'name': (it.get('name') or it.get('品名') or code).strip(),
            'spec': it.get('spec') or it.get('规格'),
            'unit': it.get('unit') or it.get('单位'),
            'cost': it.get('cost'),
            'category': it.get('category') or it.get('分类'),
            'stock': it.get('stock') or it.get('库存'),
            'barcode': it.get('barcode'),
            'remark': it.get('remark') or it.get('备注'),
        }
    if not dedup:
        return None, '没有有效货号'
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            for code, meta in dedup.items():
                price = meta['price']
                cur.execute(
                    '''INSERT INTO user_products (user_id, code, price)
                       VALUES (%s,%s,%s)
                       ON DUPLICATE KEY UPDATE price=VALUES(price), updated_at=NOW()''',
                    (user['id'], code, price),
                )
                cost_raw = meta.get('cost')
                cost = float(cost_raw) if cost_raw is not None else None
                stock_raw = meta.get('stock')
                stock = int(stock_raw) if stock_raw is not None else None
                cur.execute(
                    '''INSERT INTO team_products
                       (owner_user_id, code, name, spec, unit, price, cost, category, stock, barcode, remark)
                       VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)
                       ON DUPLICATE KEY UPDATE
                         name=VALUES(name), spec=VALUES(spec), unit=VALUES(unit),
                         price=VALUES(price), cost=VALUES(cost), category=VALUES(category),
                         stock=VALUES(stock), barcode=VALUES(barcode), remark=VALUES(remark),
                         updated_at=NOW()''',
                    (
                        user['id'], code, meta['name'],
                        meta.get('spec'), meta.get('unit'), price, cost,
                        meta.get('category'), stock,
                        meta.get('barcode'), meta.get('remark'),
                    ),
                )
            cur.execute(
                '''UPDATE stall_applications
                   SET status='approved',
                       admin_message=CONCAT('已上传 ', %s, ' 个货号（已去重）')
                   WHERE id = (
                     SELECT id FROM (
                       SELECT id FROM stall_applications
                       WHERE user_id=%s ORDER BY id DESC LIMIT 1
                     ) t
                   )''',
                (len(dedup), user['id']),
            )
    finally:
        conn.close()
    return {
        'clientId': client_id,
        'count': len(dedup),
        'deduped': True,
    }, None


def user_by_client_id(client_id):
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            cur.execute('SELECT * FROM users WHERE client_id=%s', (client_id,))
            return cur.fetchone()
    finally:
        conn.close()


def ensure_user(client_id, phone=None, password=None):
    """有 clientId 则查找；注册时创建用户。"""
    u = user_by_client_id(client_id)
    if u:
        return u
    if not phone or not password:
        return None
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            cur.execute(
                'INSERT INTO users (phone, password_hash, client_id) VALUES (%s,%s,%s)',
                (phone, generate_password_hash(password), client_id),
            )
            cur.execute('SELECT * FROM users WHERE client_id=%s', (client_id,))
            return cur.fetchone()
    finally:
        conn.close()


def latest_stall(user_id):
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            cur.execute(
                '''SELECT * FROM stall_applications
                   WHERE user_id=%s ORDER BY id DESC LIMIT 1''',
                (user_id,),
            )
            return cur.fetchone()
    finally:
        conn.close()


def stall_payload(row, client_id):
    if not row:
        return {
            'clientId': client_id,
            'stallUrl': '',
            'stallId': None,
            'status': 'none',
            'message': '尚未提交档口',
            'submittedAt': None,
            'updatedAt': None,
        }
    return {
        'clientId': client_id,
        'stallUrl': row['stall_url'],
        'stallId': row['stall_id'],
        'status': row['status'],
        'message': row['admin_message'] or '',
        'submittedAt': row['submitted_at'].isoformat() if row['submitted_at'] else None,
        'updatedAt': row['updated_at'].isoformat() if row['updated_at'] else None,
    }


def _app_version_config():
    """App 版本检查配置：优先环境变量，其次 server/app_version.json。"""
    defaults = {
        'version': '1.0.0',
        'build': 1,
        'forceUpdate': False,
        'downloadUrl': 'https://api.imageok.cn/downloads/tukorder.apk',
        'notes': '',
    }
    path = os.path.join(os.path.dirname(__file__), '..', 'app_version.json')
    if os.path.isfile(path):
        try:
            with open(path, encoding='utf-8') as f:
                file_cfg = json.load(f)
            if isinstance(file_cfg, dict):
                defaults.update(file_cfg)
        except (OSError, json.JSONDecodeError):
            pass

    env_version = (os.environ.get('APP_VERSION') or '').strip()
    if env_version:
        defaults['version'] = env_version

    env_build = (os.environ.get('APP_BUILD') or '').strip()
    if env_build.isdigit():
        defaults['build'] = int(env_build)

    force_raw = (os.environ.get('APP_FORCE_UPDATE') or '').strip().lower()
    if force_raw in ('1', 'true', 'yes'):
        defaults['forceUpdate'] = True
    elif force_raw in ('0', 'false', 'no'):
        defaults['forceUpdate'] = False

    env_url = (os.environ.get('APP_DOWNLOAD_URL') or '').strip()
    if env_url:
        defaults['downloadUrl'] = env_url

    env_notes = os.environ.get('APP_UPDATE_NOTES')
    if env_notes is not None:
        defaults['notes'] = env_notes.strip()

    return defaults


def _apk_file_path():
    return os.path.normpath(
        os.path.join(os.path.dirname(__file__), '..', 'downloads', 'tukorder.apk')
    )


@app.route('/downloads/tukorder.apk')
@app.route('/api/v1/app/apk')
def app_apk_download():
    """App 内更新：直链下载最新 APK。"""
    path = _apk_file_path()
    if not os.path.isfile(path):
        return fail('安装包尚未上传，请稍后再试', http_status=404)
    return send_file(
        path,
        mimetype='application/vnd.android.package-archive',
        as_attachment=True,
        download_name='tukorder.apk',
        conditional=True,
    )


@app.route('/api/v1/app/version')
def app_version():
    """返回最新 APK 版本信息，供客户端比对 build 号。"""
    return ok(_app_version_config())


@app.route('/api/v1/health')
def health():
    warnings = []
    if is_production():
        if app.config['SECRET_KEY'] in ('', 'change-me'):
            warnings.append('SECRET_KEY 未配置')
        if not (os.environ.get('ADMIN_TOKEN') or '').strip():
            warnings.append('ADMIN_TOKEN 未配置')
    return ok({
        'status': 'up',
        'time': datetime.utcnow().isoformat(),
        'warnings': warnings,
    })


@app.route('/api/v1/health/db')
def health_db():
    """检查 API 与 MySQL 是否联通（App 注册/档口/商品都依赖此库）。"""
    try:
        conn = get_conn()
        with conn.cursor() as cur:
            cur.execute('SELECT DATABASE() AS db, COUNT(*) AS n FROM users')
            row = cur.fetchone()
        conn.close()
        payload = {'database': row['db'], 'users': row['n']}
        if not is_production():
            payload['dbUser'] = os.environ.get('DB_USER')
            payload['dbName'] = os.environ.get('DB_NAME')
        return ok(payload)
    except Exception as e:
        return fail(f'数据库连接失败: {e}', http_status=503)


_TEAM_TABLES = (
    'team_members',
    'team_products',
    'team_shop_settings',
    'team_product_categories',
    'team_orders',
    'team_app_prefs',
)


@app.route('/api/v1/health/team')
def health_team():
    """检查团队表是否已迁移、团队 API 是否已部署。"""
    team_routes = [
        r.rule for r in app.url_map.iter_rules() if str(r.rule).startswith('/api/v1/team')
    ]
    missing_tables = []
    try:
        conn = get_conn()
        with conn.cursor() as cur:
            for table in _TEAM_TABLES:
                cur.execute(
                    '''SELECT COUNT(*) AS c FROM information_schema.tables
                       WHERE table_schema = DATABASE() AND table_name=%s''',
                    (table,),
                )
                if not cur.fetchone()['c']:
                    missing_tables.append(table)
        conn.close()
    except Exception as e:
        return fail(f'数据库检查失败: {e}', http_status=503)
    return ok({
        'teamApiDeployed': len(team_routes) > 0,
        'teamRouteCount': len(team_routes),
        'tablesOk': len(missing_tables) == 0,
        'missingTables': missing_tables,
    })


@app.route('/api/v1/auth/register', methods=['POST'])
@rate_limit(8, 600)
def register():
    body = request.get_json(force=True, silent=True) or {}
    phone = (body.get('phone') or '').strip()
    password = body.get('password') or ''
    client_id = (body.get('clientId') or '').strip()
    role = body.get('role')
    if not phone or not password or not client_id:
        return fail('需要 phone、password、clientId')
    if len(password) < 6:
        return fail('密码至少 6 位')
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            err = validate_boss_self_register(cur, phone, client_id, role=role)
            if err:
                return fail(err)
            cur.execute(
                'INSERT INTO users (phone, password_hash, client_id) VALUES (%s,%s,%s)',
                (phone, generate_password_hash(password), client_id),
            )
            cur.execute('SELECT * FROM users WHERE client_id=%s', (client_id,))
            new_user = cur.fetchone()
    finally:
        conn.close()
    return ok({
        'phone': phone,
        'clientId': client_id,
        'userId': new_user['id'] if new_user else None,
        'isAdmin': is_admin_phone(phone),
        'team': team_payload_for_login(new_user) if new_user else None,
        'role': 'owner',
    }, '商铺注册成功')


@app.route('/api/v1/auth/login', methods=['POST'])
@rate_limit(20, 600)
def login():
    body = request.get_json(force=True, silent=True) or {}
    phone = (body.get('phone') or '').strip()
    password = body.get('password') or ''
    client_id = (body.get('clientId') or '').strip()
    if not phone or not password:
        return fail('需要 phone、password')
    if len(password) < 6:
        return fail('密码至少 6 位')
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            cur.execute('SELECT * FROM users WHERE phone=%s', (phone,))
            user = cur.fetchone()
            if not user or not check_password_hash(user['password_hash'], password):
                return fail('账号或密码错误')
            if client_id and user['client_id'] != client_id:
                cur.execute(
                    'UPDATE users SET client_id=%s WHERE id=%s',
                    (client_id, user['id']),
                )
                user['client_id'] = client_id
    finally:
        conn.close()
    return ok({
        'phone': user['phone'],
        'clientId': user['client_id'],
        'userId': user['id'],
        'isAdmin': is_admin_phone(user['phone']),
        'team': team_payload_for_login(user),
    }, '登录成功')


@app.route('/api/v1/stall/apply', methods=['POST'])
def stall_apply():
    body = request.get_json(force=True, silent=True) or {}
    client_id = (body.get('clientId') or '').strip()
    stall_url = (body.get('stallUrl') or '').strip()
    stall_id = body.get('stallId')
    remark = (body.get('remark') or '').strip() or None
    if not client_id or not stall_url:
        return fail('需要 clientId、stallUrl')

    user = user_by_client_id(client_id)
    if not user:
        return fail('请先注册并登录（本机编号未绑定用户）')

    conn = get_conn()
    try:
        with conn.cursor() as cur:
            cur.execute(
                '''INSERT INTO stall_applications
                   (user_id, stall_url, stall_id, remark, status, admin_message)
                   VALUES (%s,%s,%s,%s,'pending','已收到，等待管理员采集')''',
                (user['id'], stall_url, stall_id, remark),
            )
            cur.execute(
                '''SELECT * FROM stall_applications
                   WHERE user_id=%s ORDER BY id DESC LIMIT 1''',
                (user['id'],),
            )
            row = cur.fetchone()
    finally:
        conn.close()
    return ok(stall_payload(row, client_id), '提交成功')


@app.route('/api/v1/stall/status')
def stall_status():
    client_id = (request.args.get('clientId') or '').strip()
    if not client_id:
        return fail('需要 clientId')
    user = user_by_client_id(client_id)
    if not user:
        return ok(stall_payload(None, client_id))
    row = latest_stall(user['id'])
    return ok(stall_payload(row, client_id))


@app.route('/api/v1/products')
def products():
    client_id = (request.args.get('clientId') or '').strip()
    if not client_id:
        return fail('需要 clientId')
    user = user_by_client_id(client_id)
    if not user:
        return fail('用户不存在')
    stall = latest_stall(user['id'])
    if not stall or stall['status'] != 'approved':
        return fail('尚未审核通过，无法下载')

    conn = get_conn()
    try:
        with conn.cursor() as cur:
            cur.execute(
                '''SELECT code, name, spec, unit, price, cost, category, stock, barcode, remark
                   FROM team_products WHERE owner_user_id=%s ORDER BY code''',
                (user['id'],),
            )
            rows = cur.fetchall()
            if not rows:
                cur.execute(
                    'SELECT code, price FROM user_products WHERE user_id=%s ORDER BY code',
                    (user['id'],),
                )
                up_rows = cur.fetchall()
                data = [
                    {'code': r['code'], 'name': r['code'], 'price': float(r['price'])}
                    for r in up_rows
                ]
                return ok(data)
    finally:
        conn.close()
    data = [
        {
            'code': r['code'],
            'name': r.get('name') or r['code'],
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
    ]
    return ok(data)


@app.route('/api/v1/admin/stalls', methods=['GET'])
@require_admin
def admin_list_stalls():
    status = request.args.get('status')
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            sql = '''SELECT s.*, u.phone, u.client_id
                     FROM stall_applications s
                     JOIN users u ON u.id = s.user_id'''
            args = []
            if status:
                sql += ' WHERE s.status=%s'
                args.append(status)
            sql += ' ORDER BY s.id DESC LIMIT 200'
            cur.execute(sql, args)
            rows = cur.fetchall()
    finally:
        conn.close()
    return ok(rows)


@app.route('/api/v1/admin/stall/status', methods=['POST'])
@require_admin
def admin_set_status():
    body = request.get_json(force=True, silent=True) or {}
    client_id = (body.get('clientId') or '').strip()
    status = (body.get('status') or '').strip()
    message = (body.get('message') or '').strip() or None
    if status not in ('pending', 'collecting', 'approved', 'rejected'):
        return fail('无效 status')
    user = user_by_client_id(client_id)
    if not user:
        return fail('用户不存在')
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            cur.execute(
                '''UPDATE stall_applications SET status=%s, admin_message=%s
                   WHERE id = (
                     SELECT id FROM (
                       SELECT id FROM stall_applications
                       WHERE user_id=%s ORDER BY id DESC LIMIT 1
                     ) t
                   )''',
                (status, message, user['id']),
            )
            cur.execute(
                '''SELECT * FROM stall_applications
                   WHERE user_id=%s ORDER BY id DESC LIMIT 1''',
                (user['id'],),
            )
            row = cur.fetchone()
    finally:
        conn.close()
    return ok(stall_payload(row, client_id))


@app.route('/api/v1/admin/products/upload', methods=['POST'])
@require_admin
def admin_upload_products():
    """上传商品 JSON，按货号去重（同货号保留本次最后一条价格）。"""
    body = request.get_json(force=True, silent=True) or {}
    client_id = (body.get('clientId') or '').strip()
    items = body.get('products') or body.get('data') or []
    if not client_id:
        return fail('需要 clientId')
    if not isinstance(items, list) or not items:
        return fail('需要 products 数组')
    data, err = _upload_products_for_user(client_id, items)
    if err:
        return fail(err)
    return ok(data, '上传成功')


# ---------- App 管理员（手机号 13429142148 登录，Header 鉴权） ----------


@app.route('/api/v1/app/admin/stalls', methods=['GET'])
@require_admin_app
def app_admin_list_stalls():
    status = request.args.get('status')
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            sql = '''SELECT s.*, u.phone, u.client_id
                     FROM stall_applications s
                     JOIN users u ON u.id = s.user_id'''
            args = []
            if status:
                sql += ' WHERE s.status=%s'
                args.append(status)
            sql += ' ORDER BY s.id DESC LIMIT 200'
            cur.execute(sql, args)
            rows = cur.fetchall()
    finally:
        conn.close()
    return ok(_serialize_stall_rows(rows))


@app.route('/api/v1/app/admin/stall/status', methods=['POST'])
@require_admin_app
def app_admin_set_status():
    body = request.get_json(force=True, silent=True) or {}
    client_id = (body.get('clientId') or '').strip()
    status = (body.get('status') or '').strip()
    message = (body.get('message') or '').strip() or None
    if status not in ('pending', 'collecting', 'approved', 'rejected'):
        return fail('无效 status')
    user = user_by_client_id(client_id)
    if not user:
        return fail('用户不存在')
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            cur.execute(
                '''UPDATE stall_applications SET status=%s, admin_message=%s
                   WHERE id = (
                     SELECT id FROM (
                       SELECT id FROM stall_applications
                       WHERE user_id=%s ORDER BY id DESC LIMIT 1
                     ) t
                   )''',
                (status, message, user['id']),
            )
            cur.execute(
                '''SELECT * FROM stall_applications
                   WHERE user_id=%s ORDER BY id DESC LIMIT 1''',
                (user['id'],),
            )
            row = cur.fetchone()
    finally:
        conn.close()
    return ok(stall_payload(row, client_id))


@app.route('/api/v1/app/admin/products/upload', methods=['POST'])
@require_admin_app
def app_admin_upload_products():
    body = request.get_json(force=True, silent=True) or {}
    client_id = (body.get('clientId') or '').strip()
    items = body.get('products') or body.get('data') or []
    if not client_id:
        return fail('需要 clientId')
    if not isinstance(items, list) or not items:
        return fail('需要 products 数组')
    data, err = _upload_products_for_user(client_id, items)
    if err:
        return fail(err)
    return ok(data, '上传成功')


def _user_public_row(row):
    return {
        'id': row['id'],
        'phone': row['phone'],
        'clientId': row['client_id'],
        'nickname': row.get('nickname'),
        'createdAt': row['created_at'].isoformat() if row.get('created_at') else None,
        'updatedAt': row['updated_at'].isoformat() if row.get('updated_at') else None,
        'isAdmin': is_admin_phone(row['phone']),
    }


@app.route('/api/v1/app/admin/users', methods=['GET'])
@require_admin_app
def app_admin_list_users():
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            cur.execute(
                '''SELECT id, phone, client_id, nickname, created_at, updated_at
                   FROM users ORDER BY id DESC LIMIT 500'''
            )
            rows = cur.fetchall()
    finally:
        conn.close()
    return ok([_user_public_row(r) for r in rows])


@app.route('/api/v1/app/admin/users/<int:user_id>', methods=['PUT'])
@require_admin_app
def app_admin_update_user(user_id):
    body = request.get_json(force=True, silent=True) or {}
    phone = (body.get('phone') or '').strip()
    password = body.get('password') or ''
    nickname = (body.get('nickname') or '').strip() or None
    client_id = (body.get('clientId') or body.get('client_id') or '').strip()

    conn = get_conn()
    try:
        with conn.cursor() as cur:
            cur.execute('SELECT * FROM users WHERE id=%s', (user_id,))
            user = cur.fetchone()
            if not user:
                return fail('用户不存在')
            if is_admin_phone(user['phone']) and phone and phone != user['phone']:
                return fail('不能修改管理员手机号')

            new_phone = phone or user['phone']
            new_client = client_id or user['client_id']

            cur.execute('SELECT id FROM users WHERE phone=%s AND id<>%s', (new_phone, user_id))
            if cur.fetchone():
                return fail('手机号已被占用')
            if new_client:
                cur.execute(
                    'SELECT id FROM users WHERE client_id=%s AND id<>%s',
                    (new_client, user_id),
                )
                if cur.fetchone():
                    return fail('本机编号已被占用')

            sets = ['phone=%s', 'client_id=%s', 'nickname=%s']
            args = [new_phone, new_client, nickname]
            if password:
                if len(password) < 6:
                    return fail('密码至少 6 位')
                sets.append('password_hash=%s')
                args.append(generate_password_hash(password))
            args.append(user_id)
            cur.execute(
                'UPDATE users SET ' + ', '.join(sets) + ' WHERE id=%s',
                args,
            )
            cur.execute('SELECT * FROM users WHERE id=%s', (user_id,))
            updated = cur.fetchone()
    finally:
        conn.close()
    return ok(_user_public_row(updated), '已更新')


@app.route('/api/v1/app/admin/users/<int:user_id>', methods=['DELETE'])
@require_admin_app
def app_admin_delete_user(user_id):
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            cur.execute('SELECT * FROM users WHERE id=%s', (user_id,))
            user = cur.fetchone()
            if not user:
                return fail('用户不存在')
            if is_admin_phone(user['phone']):
                return fail('不能删除管理员账号')
            cur.execute('DELETE FROM users WHERE id=%s', (user_id,))
    finally:
        conn.close()
    return ok({'id': user_id}, '已删除')


register_team_routes(app, ok, fail)
