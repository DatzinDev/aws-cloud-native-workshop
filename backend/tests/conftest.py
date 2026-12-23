import os
import tempfile
from pathlib import Path

# Set up isolated local data before importing the application.
temp = tempfile.TemporaryDirectory()
os.environ["DATABASE_URL"] = "sqlite:///" + str(Path(temp.name) / "tickets.db")
os.environ["UPLOAD_DIR"] = str(Path(temp.name) / "uploads")
os.environ["JWT_SECRET"] = "test-secret-not-for-production-00000000000"
os.environ["DEMO_USER_PASSWORD"] = "student-test-password"
os.environ["DEMO_IT_PASSWORD"] = "it-test-password"
