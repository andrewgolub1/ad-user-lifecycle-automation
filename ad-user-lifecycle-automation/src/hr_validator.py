import csv
import re
from pathlib import Path

ALLOWED_DEPARTMENTS = {"IT", "HR", "Finance", "Sales"}
ALLOWED_ACTIONS = {"Onboard", "Offboard"}

def sanitize_name(value:str) -> str:
    cleaned = re.sub(r"[^a-zA-Z]", "", value.strip())
    return cleaned.capitalize()

def process_hr_requests(input_path: Path, valid_out: Path, rejected_out: Path) -> None:
    valid_out.parent.mkdir(parents=True, exist_ok=True)
    valid_rows = []
    rejected_rows = []
    seen_records = set()

    with input_path.open(mode="r", encoding="utf-8-sig", newline="") as f:
        reader = csv.DictReader(f)
        for line_num, row in enumerate(reader, start=2):
            action = (row.get("Action") or "").strip()
            first_name = sanitize_name(row.get("FirstName") or "")
            last_name = sanitize_name(row.get("LastName") or "")
            department = (row.get("Department") or "").strip()
            title = (row.get("Title") or "").strip() or "Specialist"

            error_reason = None

            if action not in ALLOWED_ACTIONS:
                error_reason = f"Invalid Action '{action}'"
            elif not first_name or not last_name:
                error_reason = "Missing or invalid FirstName/LastName"
            elif department not in ALLOWED_DEPARTMENTS:
                error_reason = f"Unknown department '{department}'"
            else:
                sam_account = f"{first_name[0].lower()}.{last_name.lower()}"[:20]
                record_key = (action, sam_account)
                if record_key in seen_records:
                    error_reason = f"Duplicate {action} request for '{sam_account}'"
                else:
                    seen_records.add(record_key)

            if error_reason:
                rejected_rows.append(
                    {
                        "Line": line_num,
                        "Action": action,
                        "FirstName": row.get("FirstName", ""),
                        "LastName": row.get("LastName", ""),
                        "Department": department,
                        "Reason": error_reason,
                    }
                )

            else:
                valid_rows.append(
                    {
                        "Action": action,
                        "FirstName": row.get("FirstName", ""),
                        "LastName": row.get("LastName", ""),
                        "SamAccountName":sam_account,
                        "Department": department,
                        "Title": title,
                    }
                )
    with valid_out.open(mode="w", encoding="utf-8", newline="") as f:
        fieldnames = ["Action", "FirstName", "LastName", "SamAccountName", "Department", "Title"]
        writer = csv.DictWriter(f, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(valid_rows)

    with rejected_out.open(mode="w",encoding="utf-8", newline="") as f:
        fieldnames = ["Line", "Action", "FirstName", "LastName", "Department", "Reason"]
        writer = csv.DictWriter(f, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rejected_rows)

    print(f"[DONE] Valid requests: {len(valid_rows)} -> {valid_out}")
    print(f"[Warn] Rejected requests: {len(rejected_rows)} -> {rejected_out}")

if __name__ == "__main__":
    process_hr_requests(
        input_path=Path("data/hr_requests.csv"),
        valid_out=Path("output/validated_requests.csv"),
        rejected_out=Path("output/rejected_requests.csv"),
    )
