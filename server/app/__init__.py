import json
import os
import uuid
from datetime import datetime
from functools import wraps

import pymysql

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


def normalize_login_device(raw):
    """客户端 deviceType：mobile / desktop。"""
    s = (raw or '').strip().lower()
    if s in ('mobile', 'android', 'ios', 'phone', '手机', '手机端'):
        return 'mobile'
    if s in ('desktop', 'windows', 'pc', '电脑', '电脑端'):
        return 'desktop'
    return 'mobile' if s == '' else s[:16]


_last_login_device_ready = False


def _ensure_last_login_device_column():
    """线上旧库可能缺少 last_login_device，登录 UPDATE 会 500；启动时自动补列。"""
    global _last_login_device_ready
    if _last_login_device_ready:
        return
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            cur.execute(
                '''SELECT COUNT(*) AS c FROM information_schema.columns
                   WHERE table_schema = DATABASE()
                     AND table_name = 'users'
                     AND column_name = 'last_login_device' ''',
            )
            if not cur.fetchone()['c']:
                cur.execute(
                    '''ALTER TABLE users
                       ADD COLUMN last_login_device VARCHAR(16) NULL
                       COMMENT 'mobile=手机端 desktop=电脑端' AFTER client_id''',
                )
    finally:
        conn.close()
    _last_login_device_ready = True


def device_type_label(device):
    if device == 'mobile':
        return '手机端'
    if device == 'desktop':
        return '电脑端'
    return '其他设备'


def _release_client_id_from_others(cur, client_id, keep_user_id):
    """同一手机换账号登录：先释放其它用户占用的本机 client_id，避免 uk_client_id 冲突。"""
    if not client_id:
        return
    cur.execute(
        'SELECT id FROM users WHERE client_id=%s AND id<>%s',
        (client_id, keep_user_id),
    )
    for row in cur.fetchall():
        cur.execute(
            'UPDATE users SET client_id=%s WHERE id=%s',
            (str(uuid.uuid4()), row['id']),
        )


def _bind_client_id_to_user(cur, client_id, user_id, device):
    """将本机 client_id 绑定到当前登录用户（自动处理换号登录）。"""
    if not client_id:
        return
    _release_client_id_from_others(cur, client_id, user_id)
    cur.execute(
        '''UPDATE users SET client_id=%s, last_login_device=%s WHERE id=%s''',
        (client_id, device, user_id),
    )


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


def _app_version_config():
    """App 版本检查配置：优先环境变量，其次 server/app_version.json，
    最后合并 server/windows_version.json（由 build-windows.yml 部署生成）。

    返回字段：
    - Android: version / build / forceUpdate / downloadUrl / notes
    - Windows: windowsVersion / windowsBuild / windowsDownloadUrl /
              windowsReleaseNotes（缺失时客户端按平台回退默认值）
    """
    defaults = {
        'version': '1.0.0',
        'build': 1,
        'forceUpdate': False,
        'downloadUrl': 'https://api.imageok.cn/downloads/tukorder.apk',
        'notes': '',
        'windowsVersion': '1.0.0',
        'windowsBuild': 1,
        'windowsDownloadUrl': 'https://api.imageok.cn/downloads/tukorder-setup.exe',
        'windowsReleaseNotes': '',
    }
    base_dir = os.path.join(os.path.dirname(__file__), '..')
    for fname in ('app_version.json', 'windows_version.json'):
        path = os.path.join(base_dir, fname)
        if not os.path.isfile(path):
            continue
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

    env_win_url = (os.environ.get('APP_WINDOWS_DOWNLOAD_URL') or '').strip()
    if env_win_url:
        defaults['windowsDownloadUrl'] = env_win_url

    env_win_build = (os.environ.get('APP_WINDOWS_BUILD') or '').strip()
    if env_win_build.isdigit():
        defaults['windowsBuild'] = int(env_win_build)

    env_win_version = (os.environ.get('APP_WINDOWS_VERSION') or '').strip()
    if env_win_version:
        defaults['windowsVersion'] = env_win_version

    env_win_notes = os.environ.get('APP_WINDOWS_UPDATE_NOTES')
    if env_win_notes is not None:
        defaults['windowsReleaseNotes'] = env_win_notes.strip()

    # 若 windows_version.json 未写说明，复用 Android 的 notes（同一次发版）
    if not (defaults.get('windowsReleaseNotes') or '').strip():
        android_notes = (defaults.get('notes') or '').strip()
        if android_notes:
            defaults['windowsReleaseNotes'] = android_notes

    return defaults


def _apk_file_path():
    return os.path.normpath(
        os.path.join(os.path.dirname(__file__), '..', 'downloads', 'tukorder.apk')
    )


def _windows_setup_path():
    return os.path.normpath(
        os.path.join(os.path.dirname(__file__), '..', 'downloads', 'tukorder-setup.exe')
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


@app.route('/downloads/tukorder-setup.exe')
@app.route('/api/v1/app/windows')
def app_windows_setup_download():
    """Windows 桌面版直链下载（Inno Setup 安装包）。"""
    path = _windows_setup_path()
    if not os.path.isfile(path):
        return fail('Windows 安装包尚未上传，请稍后再试', http_status=404)
    return send_file(
        path,
        mimetype='application/octet-stream',
        as_attachment=True,
        download_name='tukorder-setup.exe',
        conditional=True,
    )


@app.route('/api/v1/app/version')
def app_version():
    """返回最新 Android + Windows 版本信息，供客户端按平台比对 build 号。"""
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
    """检查 API 与 MySQL 是否联通（App 注册/团队/商品都依赖此库）。"""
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
        _ensure_last_login_device_column()
        with conn.cursor() as cur:
            err = validate_boss_self_register(cur, phone, client_id, role=role)
            if err:
                return fail(err)
            device = normalize_login_device(body.get('deviceType') or body.get('device'))
            cur.execute(
                '''INSERT INTO users (phone, password_hash, client_id, last_login_device)
                   VALUES (%s,%s,%s,%s)''',
                (phone, generate_password_hash(password), client_id, device),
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
    try:
        _ensure_last_login_device_column()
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
                device = normalize_login_device(
                    body.get('deviceType') or body.get('device'),
                )
                if client_id:
                    _bind_client_id_to_user(
                        cur, client_id, user['id'], device,
                    )
                    user['client_id'] = client_id
                    user['last_login_device'] = device
        finally:
            conn.close()
        team = team_payload_for_login(user)
        return ok({
            'phone': user['phone'],
            'clientId': user['client_id'],
            'userId': user['id'],
            'isAdmin': is_admin_phone(user['phone']),
            'team': team,
        }, '登录成功')
    except pymysql.err.IntegrityError as exc:
        app.logger.exception('login integrity error')
        if exc.args and exc.args[0] == 1062:
            return fail(
                '本机已绑定其它账号，请退出后重试或联系管理员',
                http_status=400,
            )
        return fail('登录服务异常，请稍后重试', http_status=500)
    except Exception as exc:
        app.logger.exception('login failed')
        return fail('登录服务异常，请稍后重试', http_status=500)


@app.route('/api/v1/auth/change-password', methods=['POST'])
@rate_limit(10, 600)
def change_password():
    """修改当前账号密码。通过 clientId 反查用户，校验旧密码后写入新密码。

    要求：旧密码正确、新密码 ≥ 6 位、不与旧密码相同；成功后保持当前 session。
    """
    try:
        body = request.get_json(force=True, silent=True) or {}
        client_id = (body.get('clientId') or '').strip()
        old_pwd = body.get('oldPassword') or ''
        new_pwd = body.get('newPassword') or ''
        if not client_id:
            return fail('需要 clientId')
        if not old_pwd or not new_pwd:
            return fail('需要 oldPassword 和 newPassword')
        if len(new_pwd) < 6:
            return fail('新密码至少 6 位')
        if new_pwd == old_pwd:
            return fail('新密码不能与原密码相同')
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    'SELECT id, password_hash FROM users WHERE client_id=%s',
                    (client_id,),
                )
                user = cur.fetchone()
                if not user:
                    return fail('未登录或会话已失效', http_status=401)
                if not check_password_hash(user['password_hash'], old_pwd):
                    return fail('原密码错误')
                cur.execute(
                    'UPDATE users SET password_hash=%s WHERE id=%s',
                    (generate_password_hash(new_pwd), user['id']),
                )
        finally:
            conn.close()
        return ok({'changed': True}, '密码已修改')
    except Exception as exc:
        app.logger.exception('change_password failed')
        return fail('修改密码失败，请稍后重试', http_status=500)


@app.route('/api/v1/auth/session-status', methods=['GET'])
@rate_limit(60, 600)
def session_status():
    """校验本机 clientId 是否仍为该账号的活跃会话（单设备登录）。"""
    try:
        _ensure_last_login_device_column()
    except Exception:
        pass
    phone = (request.args.get('phone') or '').strip()
    client_id = (request.args.get('clientId') or '').strip()
    if not phone or not client_id:
        return fail('需要 phone、clientId')
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            cur.execute(
                'SELECT client_id, last_login_device FROM users WHERE phone=%s',
                (phone,),
            )
            user = cur.fetchone()
    finally:
        conn.close()
    if not user:
        return ok({'valid': False, 'reason': 'not_found'})
    if (user.get('client_id') or '') == client_id:
        return ok({'valid': True})
    active = user.get('last_login_device') or 'desktop'
    label = device_type_label(active)
    return ok({
        'valid': False,
        'reason': 'kicked',
        'activeDevice': active,
        'message': f'您的账号已在{label}登录，本设备已自动退出',
    })


# ---------- App 管理员（手机号 13429142148 登录，Header 鉴权） ----------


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
