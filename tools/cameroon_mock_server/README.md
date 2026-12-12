# Cameroon openIMIS mock server

Standalone mock for the URL and request contracts recovered from the three
Cameroon Android APKs. It does not modify or depend on Flutter.

## Run

```bash
cd tools/cameroon_mock_server
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
.venv/bin/uvicorn app:app --host 0.0.0.0 --port 8080 --reload
```

Configure the mobile app base URL as `http://10.0.2.2:8080/` for an Android
emulator, or use the Mac's LAN IP for a physical device.

Login accepts any non-empty username and password. The returned mock token is
`cameroon-mock-token`. Protected endpoints accept either `Bearer` or `bearer`.

## Large-catalogue mode

The default is intentionally small. To simulate the client's reported volume:

```bash
MOCK_SERVICE_COUNT=30000 MOCK_ITEM_COUNT=30000 \
  .venv/bin/uvicorn app:app --host 0.0.0.0 --port 8080
```

Optional variables:

| Variable | Default | Meaning |
| --- | ---: | --- |
| `MOCK_SERVICE_COUNT` | 250 | Number of generated medical services |
| `MOCK_ITEM_COUNT` | 250 | Number of generated medical items |
| `MOCK_PAGE_SIZE` | 100 | GraphQL results returned per page |
| `MOCK_REQUIRE_AUTH` | `true` | Require a bearer token on protected calls |
| `MOCK_DELAY_MS` | 0 | Artificial delay on every request |

## Supported contracts

- `POST /api/api_fhir_r4/login/`
- `GET /api/tools/extracts/download_master_data`
- `POST /api/graphql`
- FHIR Practitioner, diagnosis, ActivityDefinition and Medication GET routes
- `POST /api/api_fhir_r4/Claim/`
- `POST /api/api_fhir_r4/Communication/`
- Legacy `/rest/api/` commissions, control-number and receipt routes
- `GET /Images/Updated/{value}`
- `/__mock__/state`, `/__mock__/reset`, and `/health` test helpers

GraphQL dispatches by operation name. It covers the operations documented in
`CAMEROON_APK_URL_AND_API_CONTRACT.md`, including claims, enrolment, policy,
renewal, reports, mutation logs, cheque lookup and paginated catalogues.

This is a contract and performance-development double, not a simulation of all
openIMIS business rules. It must never be exposed as a production service.

## Test

```bash
.venv/bin/python -m unittest -v test_app.py
```

