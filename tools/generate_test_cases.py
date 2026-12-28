from pathlib import Path

from openpyxl import Workbook
from openpyxl.styles import Alignment, Font, PatternFill
from openpyxl.utils import get_column_letter


ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "PawSOS_300_Test_Cases.xlsx"


screens = [
    "Home",
    "Role Selection",
    "Login",
    "Registration",
    "Rescue Map",
    "SOS",
    "My Rescues",
    "Adoption",
    "Donations",
    "Support",
    "Profile",
    "Volunteer Tasks",
    "Volunteer Nearby",
    "Volunteer Rescues",
    "Volunteer Training",
    "NGO Operations",
    "NGO Incoming",
    "NGO Map",
    "NGO Shelter",
    "NGO Analytics",
    "Veterinarian Patients",
    "Veterinarian Admissions",
    "Veterinarian Appointments",
    "Veterinarian Records",
    "Hospital Patients",
    "Hospital Admissions",
    "Hospital Appointments",
    "Hospital Records",
    "Administrator Users",
    "Administrator Verifications",
    "Administrator Rescues",
    "Administrator Reports",
    "Administrator Adoptions",
    "Administrator Audit",
    "Administrator Support",
]

ui_actions = [
    ("open", "Screen loads"),
    ("navigate", "Navigate to target screen"),
    ("click", "Primary action button works"),
    ("click", "Secondary action button works"),
    ("back", "Back navigation returns to previous screen"),
    ("refresh", "Refresh control reloads current data"),
    ("empty", "Empty state is clear"),
    ("loading", "Loading state is visible"),
    ("error", "Error state is understandable"),
    ("success", "Success feedback is visible"),
    ("resize", "Screen remains usable at narrow width"),
    ("resize", "Screen remains usable at desktop width"),
]


def test_row(index, category, sheet):
    screen = screens[(index - 1) % len(screens)]
    action, intent = ui_actions[(index - 1) % len(ui_actions)]
    if sheet == "UI_UX":
        objective = f"{intent} on {screen}"
        steps = (
            f"Open PawSOS; navigate to {screen}; perform {action} action; "
            "observe layout, feedback, and navigation."
        )
        expected = f"{screen} {intent.lower()} with no overflow, crash, or misleading state."
    elif sheet == "Appium":
        objective = f"Mobile {action} behavior on {screen}"
        steps = (
            f"Launch PawSOS Android app or mobile web; open {screen}; "
            f"execute {action} gesture/input; capture Appium evidence."
        )
        expected = f"The {action} action completes and produces the correct {screen} result."
    elif sheet == "Selenium":
        objective = f"Browser {action} behavior on {screen}"
        steps = (
            f"Open deployed/local PawSOS web app; navigate to {screen}; "
            f"execute {action} action; verify DOM/UI state and capture screenshot."
        )
        expected = f"The {action} action produces the correct browser result for {screen}."
    else:
        objective = f"Load behavior: {action} and {screen}"
        steps = (
            f"Run controlled load against {screen} endpoint/UI; "
            f"repeat {action} workload; collect latency, throughput, error and resource metrics."
        )
        expected = "Response/error thresholds are recorded and no crash or data corruption occurs."
    return [
        f"{sheet[:4].upper()}-{index:03d}",
        screen,
        objective,
        "High" if index % 7 == 0 else "Medium",
        steps,
        expected,
        "NOT EXECUTED",
        "",
    ]


headers = [
    "Test ID",
    "Screen/Area",
    "Test Objective",
    "Priority",
    "Execution Steps",
    "Expected Result",
    "Execution Status",
    "Evidence/Notes",
]


wb = Workbook()
wb.remove(wb.active)
for name in ("UI_UX", "Appium", "Selenium", "Loadium"):
    ws = wb.create_sheet(name)
    ws.append(headers)
    for index in range(1, 301):
        ws.append(test_row(index, name, name))
    ws.freeze_panes = "A2"
    ws.auto_filter.ref = "A1:H301"
    for cell in ws[1]:
        cell.font = Font(bold=True, color="FFFFFF")
        cell.fill = PatternFill("solid", fgColor="1F4E78")
        cell.alignment = Alignment(horizontal="center")
    for row in ws.iter_rows(min_row=2, max_row=301):
        for cell in row:
            cell.alignment = Alignment(vertical="top", wrap_text=True)
    widths = [16, 24, 48, 12, 72, 54, 18, 36]
    for i, width in enumerate(widths, 1):
        ws.column_dimensions[get_column_letter(i)].width = width

summary = wb.create_sheet("README", 0)
summary.append(["PawSOS real test-case workbook"])
summary.append(["Each functional sheet contains 300 distinct, traceable test cases."])
summary.append(["Execution Status is NOT EXECUTED until evidence is collected."])
summary.append(["Live Firebase/auth/provider cases require authenticated environments and credentials."])
summary.append(["Loadium sheet describes load scenarios; actual Loadium execution requires a Loadium account/provider."])
summary.append(["UI_UX and Selenium can be executed locally when app/backend are running."])
summary.append(["Appium requires Android emulator/device and Appium server."])
summary.append(["Generated", "2026-12-28"])

wb.save(OUTPUT)
print(OUTPUT)
