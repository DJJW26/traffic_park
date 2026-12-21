"""An operator provisions a local attendant without exposing staff registration."""
import os
from uuid import uuid4

import psycopg
import pytest
from fastapi.testclient import TestClient

from server.admin import create_staff, reset_password
from server.main import app


def test_local_provisioning_and_reset():
    name, password, new_password = (uuid4().hex for _ in range(3))
    with psycopg.connect(os.environ['DATABASE_URL'], autocommit=True) as conn:
        assert conn.info.dbname.endswith('_test')
        create_staff(name, password)
        try:
            with pytest.raises(ValueError, match='already exists'):
                create_staff(name.upper(), new_password)
            with TestClient(app) as client:
                original = {'username': name, 'password': password}
                result = client.post('/auth/login', json=original).json()
                assert result['user']['role'] == 'staff'
                auth = {'Authorization': 'Bearer ' + result['token']}
                assert client.get('/staff/roster', headers=auth).status_code == 200
                reset_password(name, new_password)
                assert client.get('/staff/roster', headers=auth).status_code == 401
                assert client.post('/auth/login', json=original).status_code == 401
                result = client.post('/auth/login', json={**original, 'password': new_password})
                assert result.status_code == 200
        finally:
            conn.execute("DELETE FROM users WHERE username = %s", (name,))
