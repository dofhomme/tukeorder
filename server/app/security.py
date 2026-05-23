"""轻量安全辅助：请求限速、CORS 配置。"""
import os
import time
from collections import defaultdict
from functools import wraps

from flask import jsonify, request
from flask_cors import CORS

# endpoint+IP -> [timestamp, ...]  （兼容 Python 3.6，不用 dict[str, ...] 注解）
_rate_buckets = defaultdict(list)


def configure_cors(app) -> None:
    """生产环境请设置 ALLOWED_ORIGINS=https://your.domain,https://another"""
    origins = (os.environ.get('ALLOWED_ORIGINS') or '').strip()
    if origins:
        CORS(
            app,
            resources={r'/api/*': {'origins': [o.strip() for o in origins.split(',') if o.strip()]}},
        )
    else:
        CORS(app)


def rate_limit(max_calls: int, window_seconds: int):
    """内存限速（单进程有效；多 worker 时建议前置 Nginx limit_req）。"""

    def decorator(f):
        @wraps(f)
        def wrapped(*args, **kwargs):
            key = f'{request.endpoint}:{request.remote_addr or "unknown"}'
            now = time.time()
            window = window_seconds
            hits = [t for t in _rate_buckets[key] if now - t < window]
            if len(hits) >= max_calls:
                return (
                    jsonify(
                        {
                            'code': 429,
                            'message': '请求过于频繁，请稍后再试',
                            'data': None,
                        }
                    ),
                    429,
                )
            hits.append(now)
            _rate_buckets[key] = hits
            return f(*args, **kwargs)

        return wrapped

    return decorator


def is_production() -> bool:
    return os.environ.get('FLASK_ENV', '').lower() == 'production'
