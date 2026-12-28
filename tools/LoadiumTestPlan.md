# Loadium test execution

Loadium/Locust rows in the workbook require a Loadium account or external load runner. The repository cannot truthfully execute load cases without a target backend and provider credentials.

Before execution:

1. Set `PAWSOS_LOAD_TARGET` to the verified public API URL.
2. Do not use real credentials or real rescue data.
3. Start with low virtual-user counts.
4. Capture latency, throughput, error rate and resource metrics.
