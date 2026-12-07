import json
import os
import uuid
from datetime import datetime, timezone
import boto3

dynamodb = boto3.client("dynamodb")
s3 = boto3.client("s3")

INCIDENTS_TABLE = os.environ["INCIDENTS_TABLE"]
REPORTS_BUCKET = os.environ["REPORTS_BUCKET"]


def lambda_handler(event, context):
    now = datetime.now(timezone.utc).isoformat()
    incident_id = str(uuid.uuid4())
    records = event.get("Records", [])
    message_raw = records[0].get("Sns", {}).get("Message", "{}") if records else json.dumps(event)

    try:
        message_obj = json.loads(message_raw)
    except Exception:
        message_obj = {"raw_message": message_raw}

    report = {
        "incident_id": incident_id,
        "timestamp": now,
        "alarm_name": message_obj.get("AlarmName", "shopops-eks-node-cpu-high"),
        "new_state": message_obj.get("NewStateValue", "ALARM"),
        "reason": message_obj.get("NewStateReason", "Triggered via SNS"),
        "details": message_obj,
    }

    dynamodb.put_item(
        TableName=INCIDENTS_TABLE,
        Item={
            "id": {"S": incident_id},
            "timestamp": {"S": now},
            "alarm_name": {"S": report["alarm_name"]},
            "state": {"S": report["new_state"]},
            "report_json": {"S": json.dumps(report)},
        },
    )

    s3_key = f"incidents/{now[:10]}/{incident_id}.json"
    s3.put_object(
        Bucket=REPORTS_BUCKET,
        Key=s3_key,
        Body=json.dumps(report, indent=2).encode("utf-8"),
        ContentType="application/json",
    )

    return {"statusCode": 200, "incident_id": incident_id, "s3_key": s3_key}
