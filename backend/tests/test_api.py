import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import boto3
from botocore.stub import ANY, Stubber
from fastapi.testclient import TestClient

# Set up isolated local data before importing the application.
temp = tempfile.TemporaryDirectory()
os.environ["DATABASE_URL"] = "sqlite:///" + str(Path(temp.name) / "tickets.db")
os.environ["UPLOAD_DIR"] = str(Path(temp.name) / "uploads")
os.environ["JWT_SECRET"] = "test-secret-not-for-production-00000000000"
os.environ["DEMO_USER_PASSWORD"] = "student-test-password"
os.environ["DEMO_IT_PASSWORD"] = "it-test-password"

from app import storage
from app.main import app
from app.auth import hash_password
from app.database import Session, User, db_credentials


def aws_client(service, config=None):
    return boto3.client(service, config=config, region_name="us-east-1", aws_access_key_id="test", aws_secret_access_key="test")


class TicketTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.client = TestClient(app)
        cls.client.__enter__()
        cls.user = cls.login("user@example.com", "student-test-password")
        cls.it = cls.login("it@example.com", "it-test-password")
        with Session() as db:
            db.add(User(email="other@example.com", role="User", password_hash=hash_password("other-test-password")))
            db.commit()
        cls.other = cls.login("other@example.com", "other-test-password")

    @classmethod
    def tearDownClass(cls):
        cls.client.__exit__(None, None, None)
        temp.cleanup()

    @classmethod
    def login(cls, email, password):
        response = cls.client.post("/api/login", json={"email": email, "password": password})
        assert response.status_code == 200, response.text
        return {"Authorization": "Bearer " + response.json()["token"]}

    def new_ticket(self):
        response = self.client.post("/api/tickets", headers=self.user, json={"subject": "Impresora", "description": "No imprime"})
        self.assertEqual(response.status_code, 201, response.text)
        return response.json()["id"]

    def test_health_and_auth(self):
        self.assertEqual(self.client.get("/api/health").status_code, 200)
        self.assertEqual(self.client.get("/api/tickets").status_code, 401)
        self.assertEqual(self.client.post("/api/login", json={"email": "user@example.com", "password": "invalid"}).status_code, 401)

    def test_user_without_password_cannot_log_in(self):
        with Session() as db:
            db.add(User(email="cognito@example.com", role="User", cognito_sub="some-sub"))
            db.commit()
        response = self.client.post("/api/login", json={"email": "cognito@example.com", "password": "None"})
        self.assertEqual(response.status_code, 401)

    def test_ticket_lifecycle(self):
        self.assertEqual(self.client.post("/api/tickets", headers=self.it, json={"subject": "Prueba", "description": "No permitido"}).status_code, 403)
        ticket = self.new_ticket()
        path = f"/api/tickets/{ticket}"
        self.assertEqual(self.client.get(path, headers=self.other).status_code, 404)
        self.assertFalse(any(t["id"] == ticket for t in self.client.get("/api/tickets", headers=self.other).json()))
        self.assertIn(ticket, [t["id"] for t in self.client.get("/api/tickets", headers=self.it).json()])
        update = {"status": "in_progress", "priority": "high"}
        self.assertEqual(self.client.patch(path, headers=self.user, json=update).status_code, 403)
        self.assertEqual(self.client.patch(path, headers=self.it, json=update).status_code, 200)
        self.assertEqual(self.client.post(path + "/comments", headers=self.it, json={"body": "Lo reviso"}).status_code, 201)
        self.assertEqual(self.client.post(path + "/attachments", headers=self.user, files={"file": ("evidence.txt", b"Evidence", "text/plain")}).status_code, 201)
        result = self.client.get(path, headers=self.user).json()
        self.assertEqual(result["status"], "in_progress")
        self.assertEqual(result["comments"][0]["body"], "Lo reviso")
        file_id = result["attachments"][0]["id"]
        download_path = path + f"/attachments/{file_id}"
        self.assertEqual(self.client.get(download_path, headers=self.it).content, b"Evidence")
        self.assertEqual(self.client.get(download_path, headers=self.other).status_code, 404)
        self.assertEqual(self.client.post(path + "/attachments", headers=self.other, files={"file": ("private.txt", b"no")}).status_code, 404)
        self.assertEqual(self.client.patch(path, headers=self.it, json={"status": "resolved", "priority": "high"}).json()["status"], "resolved")

    def test_invalid_inputs(self):
        self.assertEqual(self.client.post("/api/tickets", headers=self.user, json={"subject": " ", "description": "x"}).status_code, 422)
        path = f"/api/tickets/{self.new_ticket()}"
        self.assertEqual(self.client.post(path + "/attachments", headers=self.user, files={"file": ("empty.txt", b"")}).status_code, 400)
        self.assertEqual(self.client.post(path + "/attachments", headers=self.user, files={"file": ("large.txt", b"X" * (10 * 1024 * 1024 + 1))}).status_code, 413)

    def test_attachment_in_s3(self):
        path = f"/api/tickets/{self.new_ticket()}"
        s3 = aws_client("s3", storage.S3_CONFIG)
        with Stubber(s3) as stub, patch.object(storage, "s3", s3), patch.object(storage, "S3_BUCKET", "bucket"):
            stub.add_response("put_object", {}, {"Bucket": "bucket", "Key": ANY, "Body": b"Evidence"})
            response = self.client.post(path + "/attachments", headers=self.user, files={"file": ("año 1.txt", b"Evidence")})
            self.assertEqual(response.status_code, 201, response.text)
            stub.assert_no_pending_responses()
            file_id = self.client.get(path, headers=self.user).json()["attachments"][0]["id"]
            download_path = path + f"/attachments/{file_id}"
            self.assertEqual(self.client.get(download_path, headers=self.other).status_code, 404)
            url = self.client.get(download_path, headers=self.user).json()["url"]
        self.assertIn("/attachments/", url)
        self.assertIn("X-Amz-Expires=60", url)

    def test_database_credentials_from_secret(self):
        client = aws_client("secretsmanager")
        secret = json.dumps({"username": "tickets", "password": "p@ss/word"})
        with Stubber(client) as stub, patch.dict(os.environ, {"DB_SECRET_ARN": "arn"}), patch("boto3.client", return_value=client):
            stub.add_response("get_secret_value", {"SecretString": secret}, {"SecretId": "arn"})
            self.assertEqual(db_credentials(), ("tickets", "p@ss/word"))
