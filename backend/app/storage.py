import os
from pathlib import Path
from urllib.parse import quote

import boto3
from botocore.config import Config
from fastapi.responses import FileResponse

UPLOAD_DIR = Path(os.getenv("UPLOAD_DIR", "uploads"))
S3_BUCKET = os.getenv("S3_BUCKET")
S3_PREFIX = "attachments/"
URL_SECONDS = 60

# Without S3_BUCKET, files stay on the local disk (session 1).
S3_CONFIG = Config(signature_version="s3v4")
s3 = boto3.client("s3", config=S3_CONFIG) if S3_BUCKET else None


def save_file(key, contents):
    if s3:
        s3.put_object(Bucket=S3_BUCKET, Key=S3_PREFIX + key, Body=contents)
    else:
        UPLOAD_DIR.mkdir(parents=True, exist_ok=True)
        (UPLOAD_DIR / key).write_bytes(contents)


def delete_file(key):
    if s3:
        s3.delete_object(Bucket=S3_BUCKET, Key=S3_PREFIX + key)
    else:
        (UPLOAD_DIR / key).unlink(missing_ok=True)


def download_response(key, filename):
    """Call only after checking that the user can read the ticket."""
    if s3:
        url = s3.generate_presigned_url(
            "get_object",
            Params={
                "Bucket": S3_BUCKET,
                "Key": S3_PREFIX + key,
                "ResponseContentDisposition": f"attachment; filename*=UTF-8''{quote(filename, safe='')}",
                "ResponseContentType": "application/octet-stream",
            },
            ExpiresIn=URL_SECONDS,
        )
        return {"url": url}
    path = UPLOAD_DIR / key
    if path.is_file():
        return FileResponse(path, filename=filename, media_type="application/octet-stream")
    return None
