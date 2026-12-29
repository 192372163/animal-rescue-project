import importlib.util
import os
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from datetime import datetime, timezone
from pathlib import Path

from openpyxl import load_workbook
from openpyxl.styles import Alignment, Font, PatternFill


ROOT = Path(__file__).resolve().parents[1]
WORKBOOK = ROOT / "PawSOS_300_Test_Cases.xlsx"
BACKEND = ROOT / "backend"
TEST_FILE = BACKEND / "tests" / "test_real_300.py"


def main():
    with tempfile.TemporaryDirectory(prefix="pawsos-tests-") as temporary_directory:
        report = Path(temporary_directory) / "pytest-results.xml"
        result = subprocess.run(
            [
                sys.executable,
                "-m",
                "pytest",
                str(TEST_FILE),
                "-q",
                f"--junitxml={report}",
            ],
            cwd=BACKEND,
            check=False,
        )
        if not report.exists():
            raise RuntimeError(
                f"pytest did not produce an execution report (exit code {result.returncode})"
            )
        cases = _read_results(report)

    expected_case_count = 300
    if len(cases) != expected_case_count:
        print(
            f"Expected {expected_case_count} case results, found {len(cases)}.",
            file=sys.stderr,
        )

    wb = load_workbook(WORKBOOK)
    if "REAL_300_EXECUTED" in wb.sheetnames:
        del wb["REAL_300_EXECUTED"]

    ws = wb.create_sheet("REAL_300_EXECUTED", 1)
    headers = [
        "Test ID",
        "Area",
        "Objective",
        "Priority",
        "Execution Status",
        "Evidence",
        "Executed At",
    ]
    ws.append(headers)

    cases_by_index = {case["index"]: case for case in cases}
    expected_indexes = set(range(expected_case_count))
    if set(cases_by_index) != expected_indexes:
        print(
            "pytest results do not contain each expected case ID exactly once.",
            file=sys.stderr,
        )
    real_case = _load_real_case_factory()
    executed_at = datetime.now(timezone.utc).isoformat(timespec="seconds")
    for index in range(300):
        case = cases_by_index.get(index)
        if case is None:
            case_id = f"REAL-{index + 1:03d}"
            area = "Not run"
            objective = "No pytest result was recorded for this case"
            status = "NOT EXECUTED"
            evidence = "No matching pytest result."
        else:
            case_id, name, path, method, _kwargs, expected = real_case(index)
            status = case["status"]
            if index < 100:
                area = "Public API"
                objective = (
                    f"{method.upper()} {path} returns HTTP {expected} ({name})"
                )
            elif index < 200:
                area = "Authentication"
                objective = (
                    f"Unauthenticated {method.upper()} {path} returns HTTP 401"
                )
            elif expected == 422:
                area = "Input validation"
                objective = f"Invalid input is rejected with HTTP 422 ({name})"
            else:
                area = "Authentication"
                objective = (
                    f"Unauthenticated request is rejected before input validation "
                    f"({name})"
                )
            evidence = (
                f"pytest test_real_300.py: {status}; expected HTTP {expected}."
                if status != "FAIL"
                else f"pytest test_real_300.py: failed; inspect {case['failure']}."
            )
        ws.append([
            f"REAL-{index + 1:03d}",
            area,
            objective,
            "High" if index % 10 == 0 else "Medium",
            status,
            evidence,
            executed_at,
        ])

    ws.freeze_panes = "A2"
    ws.auto_filter.ref = "A1:G301"
    for cell in ws[1]:
        cell.font = Font(bold=True, color="FFFFFF")
        cell.fill = PatternFill("solid", fgColor="1F4E78")
        cell.alignment = Alignment(horizontal="center")
    for row in ws.iter_rows(min_row=2, max_row=301):
        for cell in row:
            cell.alignment = Alignment(vertical="top", wrap_text=True)

    widths = [16, 26, 70, 12, 18, 72, 28]
    for column, width in enumerate(widths, 1):
        ws.column_dimensions[chr(64 + column)].width = width

    readme = wb["README"]
    readme["A1"] = "PawSOS test-case workbook"
    readme["A2"] = (
        "UI_UX, Appium, Selenium, and Loadium each contain 300 planned cases."
    )
    readme["A3"] = "Mark cases PASS only after execution and evidence are recorded."
    readme["A4"] = "Verified suite results and run dates are listed in VERIFIED_RUNS."
    readme["A8"] = "Workbook updated (UTC)"
    readme["B8"] = executed_at
    readme["A9"] = "Latest execution"
    readme["B9"] = "Backend pytest tests/test_real_300.py"
    readme["A10"] = "Execution result"
    readme["B10"] = (
        "Per-case results are recorded in REAL_300_EXECUTED from pytest JUnit XML."
    )
    readme["A11"] = "Other test sheets"
    readme["B11"] = (
        "Remain NOT EXECUTED until their UI, Appium, Selenium, or Loadium "
        "scenarios are run with recorded evidence."
    )
    _record_matrix_run(wb, cases, executed_at, result.returncode)
    wb.save(WORKBOOK)
    print(WORKBOOK)
    statuses = {}
    for case in cases:
        statuses[case["status"]] = statuses.get(case["status"], 0) + 1
    print(f"Per-case results: {statuses}")

    if result.returncode != 0:
        return result.returncode
    if len(cases) != expected_case_count or set(cases_by_index) != expected_indexes:
        return 1
    return 0


def _record_matrix_run(workbook, cases, executed_at, exit_code):
    sheet_name = "VERIFIED_RUNS"
    if sheet_name not in workbook.sheetnames:
        ws = workbook.create_sheet(sheet_name, 1)
        ws.append(
            [
                "Executed At (UTC)",
                "Suite",
                "Status",
                "Cases",
                "Command",
                "Evidence",
            ]
        )
        ws.freeze_panes = "A2"
        ws.auto_filter.ref = "A1:F1"
        for cell in ws[1]:
            cell.font = Font(bold=True, color="FFFFFF")
            cell.fill = PatternFill("solid", fgColor="1F4E78")
            cell.alignment = Alignment(horizontal="center")
        for column, width in enumerate([28, 32, 18, 20, 48, 72], 1):
            ws.column_dimensions[chr(64 + column)].width = width
    else:
        ws = workbook[sheet_name]
        ws.auto_filter.ref = f"A1:F{ws.max_row + 1}"

    status_counts = {}
    for case in cases:
        status_counts[case["status"]] = status_counts.get(case["status"], 0) + 1
    complete_case_ids = {case["index"] for case in cases} == set(range(300))
    status = (
        "PASS"
        if (
            exit_code == 0
            and len(cases) == 300
            and complete_case_ids
            and status_counts == {"PASS": 300}
        )
        else "FAIL"
        if status_counts.get("FAIL", 0) > 0 or exit_code != 0
        else "INCOMPLETE"
    )
    ws.append(
        [
            executed_at,
            "Backend HTTP matrix",
            status,
            f"{len(cases)} / 300",
            "python tools/update_real_test_workbook.py",
            f"pytest exit code {exit_code}; outcomes: {status_counts}",
        ]
    )
    for cell in ws[ws.max_row]:
        cell.alignment = Alignment(vertical="top", wrap_text=True)
    ws.auto_filter.ref = f"A1:F{ws.max_row}"


def _read_results(report):
    root = ET.parse(report).getroot()
    cases = []
    for element in root.iter("testcase"):
        if element.get("classname") != "tests.test_real_300":
            continue
        match = re.search(r"\[(\d+)\]$", element.get("name", ""))
        if match is None:
            continue
        index = int(match.group(1))
        failure = element.find("failure")
        error = element.find("error")
        skipped = element.find("skipped")
        if failure is not None or error is not None:
            status = "FAIL"
            detail = (
                (failure if failure is not None else error).get("message", "")
            )
        elif skipped is not None:
            status = "NOT EXECUTED"
            detail = skipped.get("message", "")
        else:
            status = "PASS"
            detail = ""
        cases.append({"index": index, "status": status, "failure": detail})
    return cases


def _load_real_case_factory():
    sys.path.insert(0, str(BACKEND))
    spec = importlib.util.spec_from_file_location("pawsos_real_tests", TEST_FILE)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Could not load test cases from {TEST_FILE}")
    module = importlib.util.module_from_spec(spec)
    working_directory = Path.cwd()
    try:
        os.chdir(BACKEND)
        spec.loader.exec_module(module)
    finally:
        os.chdir(working_directory)
    return module._real_case


if __name__ == "__main__":
    raise SystemExit(main())
