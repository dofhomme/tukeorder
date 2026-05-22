import os
from pathlib import Path

import pymysql
from dotenv import load_dotenv
from pymysql.cursors import DictCursor

# Gunicorn 进程确保能读到 /www/wwwroot/tukorder/.env
_env = Path(__file__).resolve().parent.parent / '.env'
if _env.is_file():
    load_dotenv(_env)


def get_conn():
    return pymysql.connect(
        host=os.environ.get('DB_HOST', '127.0.0.1'),
        port=int(os.environ.get('DB_PORT', 3306)),
        user=os.environ['DB_USER'],
        password=os.environ['DB_PASSWORD'],
        database=os.environ['DB_NAME'],
        charset='utf8mb4',
        cursorclass=DictCursor,
        autocommit=True,
    )
