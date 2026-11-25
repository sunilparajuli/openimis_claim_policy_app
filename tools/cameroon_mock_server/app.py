import asyncio
import io
import json
import os
import re
import uuid
import zipfile
from datetime import date, datetime, timedelta, timezone
from typing import Any, Dict, List, Optional

from fastapi import Body, FastAPI, Header, HTTPException, Query, Request, Response
from fastapi.responses import StreamingResponse
from pydantic import BaseModel


app = FastAPI(
    title="Cameroon openIMIS API mock",
    version="1.0.0",
    description="Contract mock derived from the Claims CSU, Policies CSU and Policies VIH APKs.",
)

TOKEN = "cameroon-mock-token"
HIV_MARKER_EMAIL = "newhivuser_XM7dw70J0M3N@gmail.com"
SERVICE_COUNT = int(os.getenv("MOCK_SERVICE_COUNT", "250"))
ITEM_COUNT = int(os.getenv("MOCK_ITEM_COUNT", "250"))
PAGE_SIZE = max(1, int(os.getenv("MOCK_PAGE_SIZE", "100")))
REQUIRE_AUTH = os.getenv("MOCK_REQUIRE_AUTH", "true").lower() not in {"0", "false", "no"}
DELAY_MS = max(0, int(os.getenv("MOCK_DELAY_MS", "0")))

STATE: Dict[str, Any] = {
    "claims": {},
    "families": {},
    "insurees": {},
    "policies": {},
    "premiums": {},
    "communications": [],
    "mutation_logs": {},
    "renewals": {},
}


class LoginBody(BaseModel):
    username: str
    password: str


@app.middleware("http")
async def mock_delay(request: Request, call_next):
    if DELAY_MS:
        await asyncio.sleep(DELAY_MS / 1000.0)
    return await call_next(request)


def require_auth(authorization: Optional[str]) -> None:
    if not REQUIRE_AUTH:
        return
    if not authorization or not authorization.lower().startswith("bearer "):
        raise HTTPException(status_code=401, detail="Missing bearer token")
    if authorization.split(" ", 1)[1].strip() != TOKEN:
        raise HTTPException(status_code=401, detail="Invalid bearer token")


def now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()


def mutation_result(client_id: Optional[str], label: str) -> Dict[str, Any]:
    mutation_id = client_id or str(uuid.uuid4())
    internal_id = str(uuid.uuid4())
    STATE["mutation_logs"][mutation_id] = {
        "clientMutationId": mutation_id,
        "clientMutationLabel": label,
        "status": 0,
        "error": None,
        "requestDateTime": now_iso(),
    }
    return {"clientMutationId": mutation_id, "internalId": internal_id}


def operation_name(query: str) -> str:
    match = re.search(r"\b(?:query|mutation)\s+([A-Za-z_][A-Za-z0-9_]*)", query)
    if match:
        return match.group(1)
    for known in (
        "mutationLogs", "createClaim", "createFamily", "createInsuree",
        "createPolicy", "createPremium", "renewPolicy", "deletePolicyRenewals",
    ):
        if known in query:
            return known
    raise HTTPException(status_code=400, detail="GraphQL operation name is required")


def variables_input(variables: Dict[str, Any]) -> Dict[str, Any]:
    value = variables.get("input", {})
    return value if isinstance(value, dict) else {}


def page_info(offset: int, total: int) -> Dict[str, Any]:
    end = min(total, offset + PAGE_SIZE)
    return {"hasNextPage": end < total, "hasPreviousPage": offset > 0, "endCursor": str(end)}


def generated_services(offset: int) -> Dict[str, Any]:
    end = min(SERVICE_COUNT, offset + PAGE_SIZE)
    edges = []
    for index in range(offset, end):
        number = index + 1
        edges.append({"node": {
            "id": str(uuid.uuid5(uuid.NAMESPACE_URL, "service-%s" % number)),
            "code": "SRV%05d" % number,
            "name": "Mock medical service %05d" % number,
            "price": float(500 + (number % 5000)),
            "program": {"code": "CCS" if number % 2 else "VIH"},
        }})
    return {"totalCount": SERVICE_COUNT, "pageInfo": page_info(offset, SERVICE_COUNT), "edges": edges}


def generated_items(offset: int) -> Dict[str, Any]:
    end = min(ITEM_COUNT, offset + PAGE_SIZE)
    edges = []
    for index in range(offset, end):
        number = index + 1
        edges.append({"node": {
            "id": str(uuid.uuid5(uuid.NAMESPACE_URL, "item-%s" % number)),
            "code": "ITM%05d" % number,
            "name": "Mock medical item %05d" % number,
            "price": float(100 + (number % 2500)),
        }})
    return {"totalCount": ITEM_COUNT, "pageInfo": page_info(offset, ITEM_COUNT), "edges": edges}


@app.get("/health")
def health() -> Dict[str, Any]:
    return {"status": "ok", "services": SERVICE_COUNT, "items": ITEM_COUNT, "pageSize": PAGE_SIZE}


@app.post("/api/api_fhir_r4/login/")
def login(body: LoginBody) -> Dict[str, Any]:
    if not body.username.strip() or not body.password:
        raise HTTPException(status_code=401, detail="Invalid credentials")
    return {
        "token": TOKEN,
        "exp": int((datetime.now(timezone.utc) + timedelta(hours=12)).timestamp()),
        "username": body.username.strip(),
    }


def master_data() -> Dict[str, Any]:
    return {
        "confirmationTypes": [{"code": "1", "name": "Local authority"}],
        "controls": [], "education": [],
        "familyTypes": [{"code": "H", "name": "Household"}],
        "hf": [{"id": 1, "code": "ES168", "name": "Mock Health Facility"}],
        "identificationTypes": [], "languages": [{"code": "fr", "name": "French"}],
        "locations": [], "officers": [{"code": "MOCK001", "lastName": "Officer"}],
        "payers": [],
        "products": [
            {"id": 1, "code": "CSU", "name": "CSU", "program": "CCS", "minAge": 0, "maxAge": 0},
            {"id": 2, "code": "VIH", "name": "VIH", "program": "VIH", "minAge": 0, "maxAge": 0},
        ],
        "professions": [], "relations": [], "phoneDefaults": {"countryCode": "+237"},
        "genders": [{"code": "M"}, {"code": "F"}],
        "programs": [{"code": "CCS", "name": "Cheque Sante"}, {"code": "VIH", "name": "VIH"}],
        "cheques": [{"code": "CC240524", "status": "New"}, {"code": "CC240523", "status": "Used"}],
        "ModuleConfiguration": {"layer": "fe", "is_exposed": True, "mpiMinLength": 12, "mpiMaxLength": 20, "chequeMinLength": 6},
        "mockCatalogue": {"serviceCount": SERVICE_COUNT, "itemCount": ITEM_COUNT},
    }


@app.get("/api/tools/extracts/download_master_data")
def download_master_data(authorization: Optional[str] = Header(None)):
    require_auth(authorization)
    output = io.BytesIO()
    with zipfile.ZipFile(output, "w", zipfile.ZIP_DEFLATED) as archive:
        archive.writestr("MasterData.txt", json.dumps(master_data(), ensure_ascii=False))
    output.seek(0)
    return StreamingResponse(
        output,
        media_type="application/zip",
        headers={"Content-Disposition": 'attachment; filename="MasterData.zip"'},
    )


@app.post("/api/graphql")
async def graphql(request: Request, authorization: Optional[str] = Header(None)):
    require_auth(authorization)
    payload = await request.json()
    query = str(payload.get("query", ""))
    variables = payload.get("variables") or {}
    operation = operation_name(query)
    data = graphql_data(operation, query, variables)
    return {"data": data}


def graphql_data(operation: str, query: str, variables: Dict[str, Any]) -> Dict[str, Any]:
    normalized = operation.lower()
    offset = int(variables.get("offset") or 0)

    if normalized in {"checkmutation", "mutationlogs"}:
        client_id = variables.get("clientMutationId")
        record = STATE["mutation_logs"].get(client_id)
        edges = [{"node": record}] if record else []
        return {"mutationLogs": {"totalCount": len(edges), "edges": edges}}

    if normalized in {"getservices", "claimservices"}:
        return {"medicalServices": generated_services(offset)}
    if normalized in {"getmedications", "getitems", "claimitems"}:
        return {"medicalItems": generated_items(offset)}
    if normalized in {"getdiagnosis", "claimdiagnoses"}:
        diagnoses = [{"node": {"id": str(i), "code": "D%03d" % i, "name": "Mock diagnosis %03d" % i}} for i in range(1, 11)]
        return {"diagnoses": {"totalCount": len(diagnoses), "pageInfo": page_info(offset, len(diagnoses)), "edges": diagnoses[offset:offset + PAGE_SIZE]}}
    if normalized == "getprograms":
        return {"programs": {"edges": [{"node": {"id": "1", "code": "CCS", "name": "Cheque Sante"}}, {"node": {"id": "2", "code": "VIH", "name": "VIH"}}]}}
    if normalized in {"getclaimadmins", "claimmobilesetup"}:
        return {"claimAdmins": {"totalCount": 1, "pageInfo": page_info(0, 1), "edges": [{"node": {"id": "ca-1", "code": "MOCK001", "lastName": "Administrator", "healthFacility": {"id": "hf-1", "code": "ES168", "name": "Mock Health Facility"}, "programs": [{"id": "1", "code": "CCS"}]}}]}}
    if normalized == "getpaymentlist":
        return {"claimAdmins": {"edges": [{"node": {"code": variables.get("claim_administrator_code", "MOCK001"), "healthFacility": {"id": "hf-1", "code": "ES168", "servicesPricelist": {"details": generated_services(0)["edges"]}, "itemsPricelist": {"details": generated_items(0)["edges"]}}}}]}}
    if normalized in {"getinsuree", "inquire", "getinsureeinquire", "insureeprofilequery"}:
        chfid = variables.get("chfId") or variables.get("chfid") or variables.get("insureeCHFID") or "120902348063480"
        node = {"id": "insuree-1", "uuid": "insuree-uuid-1", "chfId": chfid, "lastName": "Mock", "otherNames": "Beneficiary", "gender": {"code": "F"}, "dob": "1990-01-01"}
        if "insureeProfile" in query:
            return {"insureeProfile": node}
        return {"insurees": {"totalCount": 1, "edges": [{"node": node}]}}
    if normalized == "chequeimportline":
        code = variables.get("chequeImportLineCode", "")
        status = "Used" if code == "CC240523" else "New"
        return {"chequeimportline": {"code": code, "status": status}}
    if normalized == "validateclaimcode":
        code = str(variables.get("claimCode", ""))
        return {"validateClaimCode": bool(code) and code not in STATE["claims"]}

    if normalized == "createclaim":
        item = variables_input(variables)
        code = item.get("code") or "CLM-%s" % (len(STATE["claims"]) + 1)
        if code in STATE["claims"]:
            return {"createClaim": {"clientMutationId": item.get("clientMutationId"), "internalId": None}, "errors": ["Claim already exists"]}
        result = mutation_result(item.get("clientMutationId"), "create claim %s" % code)
        STATE["claims"][code] = dict(item, id=result["internalId"])
        return {"createClaim": result}

    mutation_map = {
        "createfamily": ("families", "createFamily"), "updatefamily": ("families", "updateFamily"),
        "createinsuree": ("insurees", "createInsuree"), "updateinsuree": ("insurees", "updateInsuree"),
        "createpolicy": ("policies", "createPolicy"), "createpremium": ("premiums", "createPremium"),
    }
    if normalized in mutation_map:
        bucket, response_key = mutation_map[normalized]
        item = variables_input(variables)
        key = item.get("uuid") or item.get("id") or item.get("chfId") or str(uuid.uuid4())
        result = mutation_result(item.get("clientMutationId"), operation)
        STATE[bucket][key] = dict(item, uuid=key)
        return {response_key: result}

    if normalized in {"renewpolicy", "renewpolicymutation"}:
        item = variables_input(variables)
        policy_uuid = item.get("uuid")
        if not policy_uuid:
            return {"renewPolicy": None, "errors": ["Expected input.uuid"]}
        STATE["renewals"][policy_uuid] = item
        return {"renewPolicy": mutation_result(item.get("clientMutationId"), "renew policy")}
    if normalized in {"deleterenewal", "deletepolicyrenewals"}:
        item = variables_input(variables)
        for renewal_uuid in item.get("uuids", []):
            STATE["renewals"].pop(renewal_uuid, None)
        return {"deletePolicyRenewals": mutation_result(item.get("clientMutationId"), "delete renewals")}
    if normalized == "getrenewals":
        return {"policyRenewals": {"totalCount": len(STATE["renewals"]), "edges": [{"node": value} for value in STATE["renewals"].values()]}}
    if normalized == "getclaims":
        return {"claims": {"totalCount": len(STATE["claims"]), "edges": [{"node": value} for value in STATE["claims"].values()]}}
    if normalized in {"getfamily", "getfamilypolicies", "getpolicy"}:
        if normalized == "getfamily":
            return {"families": {"totalCount": len(STATE["families"]), "edges": [{"node": value} for value in STATE["families"].values()]}}
        return {"policiesByFamily": {"totalCount": len(STATE["policies"]), "edges": [{"node": value} for value in STATE["policies"].values()]}}
    if normalized in {"getsnapshotpolicies", "getcumulativepolicies"}:
        statuses = {"idle": 3, "active": 12, "suspended": 2, "expired": 7, "ready": 1, "new": 6, "renewed": 4}
        return {key: {"totalCount": value} for key, value in statuses.items() if key in query}

    raise HTTPException(status_code=400, detail="Unsupported mock GraphQL operation: %s" % operation)


def fhir_bundle(resources: List[Dict[str, Any]], page_offset: int) -> Dict[str, Any]:
    start = max(0, (page_offset - 1) * PAGE_SIZE)
    page = resources[start:start + PAGE_SIZE]
    links = [{"relation": "self", "url": "mock"}]
    if start + PAGE_SIZE < len(resources):
        links.append({"relation": "next", "url": "?page-offset=%s" % (page_offset + 1)})
    return {"resourceType": "Bundle", "type": "searchset", "total": len(resources), "link": links, "entry": [{"resource": resource} for resource in page]}


@app.get("/api/api_fhir_r4/Practitioner/")
def practitioners(resourceType: Optional[str] = None, identifier: Optional[str] = None, page_offset: int = Query(1, alias="page-offset"), authorization: Optional[str] = Header(None)):
    require_auth(authorization)
    code = identifier or "MOCK001"
    resource = {"resourceType": "Practitioner", "id": "ca-1", "identifier": [{"value": code}], "name": [{"family": "Administrator"}], "extension": [{"url": "resourceType", "valueString": resourceType or "ca"}]}
    return fhir_bundle([resource], page_offset)


@app.get("/api/api_fhir_r4/CodeSystem/diagnosis/")
def diagnosis(authorization: Optional[str] = Header(None)):
    require_auth(authorization)
    return {"resourceType": "CodeSystem", "id": "diagnosis", "concept": [{"code": "D001", "display": "Mock diagnosis"}]}


@app.get("/api/api_fhir_r4/ActivityDefinition/")
def activities(page_offset: int = Query(1, alias="page-offset"), authorization: Optional[str] = Header(None)):
    require_auth(authorization)
    resources = [{"resourceType": "ActivityDefinition", "id": "SRV%05d" % (i + 1), "name": "Mock service %05d" % (i + 1)} for i in range(SERVICE_COUNT)]
    return fhir_bundle(resources, page_offset)


@app.get("/api/api_fhir_r4/Medication/")
def medications(page_offset: int = Query(1, alias="page-offset"), authorization: Optional[str] = Header(None)):
    require_auth(authorization)
    resources = [{"resourceType": "Medication", "id": "ITM%05d" % (i + 1), "code": {"text": "Mock item %05d" % (i + 1)}} for i in range(ITEM_COUNT)]
    return fhir_bundle(resources, page_offset)


@app.post("/api/api_fhir_r4/Claim/")
async def fhir_claim(request: Request, authorization: Optional[str] = Header(None)):
    require_auth(authorization)
    body = await request.json()
    claim_id = body.get("id") or str(uuid.uuid4())
    STATE["claims"][claim_id] = body
    return Response(status_code=201, content=json.dumps({"resourceType": "Claim", "id": claim_id}), media_type="application/fhir+json")


@app.post("/api/api_fhir_r4/Communication/")
async def communication(request: Request, authorization: Optional[str] = Header(None)):
    require_auth(authorization)
    body = await request.json()
    if body.get("resourceType") != "Communication":
        raise HTTPException(status_code=422, detail="resourceType must be Communication")
    body["id"] = body.get("id") or str(uuid.uuid4())
    STATE["communications"].append(body)
    return Response(status_code=201, content=json.dumps(body), media_type="application/fhir+json")


@app.post("/rest/api/policy/commissions")
async def commissions(request: Request, authorization: Optional[str] = Header(None), api_version: Optional[str] = Header(None, alias="api-version")):
    require_auth(authorization)
    if api_version != "3":
        raise HTTPException(status_code=400, detail="api-version: 3 is required")
    body = await request.json()
    if "insrance_product_code" not in body:
        raise HTTPException(status_code=422, detail="Legacy field insrance_product_code is required")
    return {"commissions": [{"officerCode": body.get("enrolment_officer_code"), "amount": 25000.0, "month": body.get("month"), "year": body.get("year")}]}


@app.post("/rest/api/GetControlNumbersForEO")
async def available_controls(request: Request, authorization: Optional[str] = Header(None)):
    require_auth(authorization)
    body = await request.json()
    amount = int(body.get("availableControlNumbers") or 5)
    return {"productCode": body.get("productCode"), "controlNumbers": ["CTRL%06d" % (i + 1) for i in range(amount)]}


@app.post("/rest/api/GetAssignedControlNumbers")
async def assigned_controls(request: Request, authorization: Optional[str] = Header(None)):
    require_auth(authorization)
    body = await request.json()
    return {"requests": body.get("requests", []), "status": "assigned"}


@app.post("/rest/api/GetControlNumber")
async def control_number(request: Request, authorization: Optional[str] = Header(None)):
    require_auth(authorization)
    body = await request.json()
    return {"controlNumber": "CTRL%06d" % (len(STATE["policies"]) + 1), "request": body}


@app.post("/rest/api/premium/receipt")
async def premium_receipt(request: Request, authorization: Optional[str] = Header(None)):
    require_auth(authorization)
    body = await request.json()
    return {"ReceiptNo": body.get("ReceiptNo"), "CHFID": body.get("CHFID"), "isValid": bool(body.get("ReceiptNo") and body.get("CHFID"))}


@app.get("/Images/Updated/{value}")
def updated_image(value: str, authorization: Optional[str] = Header(None)):
    require_auth(authorization)
    # A valid 1x1 transparent PNG.
    png = bytes.fromhex("89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c4890000000d4944415408d763f8cfc0f01f00050001ff89993d1d0000000049454e44ae426082")
    return Response(content=png, media_type="image/png", headers={"X-Mock-Photo": value})


@app.get("/__mock__/state")
def state() -> Dict[str, Any]:
    return STATE


@app.post("/__mock__/reset")
def reset() -> Dict[str, str]:
    for value in STATE.values():
        value.clear()
    return {"status": "reset"}

