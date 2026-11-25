import io
import unittest
import zipfile

from fastapi.testclient import TestClient

from app import PAGE_SIZE, TOKEN, app


class CameroonMockTest(unittest.TestCase):
    def setUp(self):
        self.client = TestClient(app)
        self.auth = {"Authorization": "Bearer %s" % TOKEN}
        self.client.post("/__mock__/reset")

    def test_login(self):
        response = self.client.post(
            "/api/api_fhir_r4/login/",
            json={"username": "officer", "password": "secret"},
        )
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["token"], TOKEN)

    def test_master_data_is_zip(self):
        response = self.client.get("/api/tools/extracts/download_master_data", headers=self.auth)
        self.assertEqual(response.status_code, 200)
        with zipfile.ZipFile(io.BytesIO(response.content)) as archive:
            self.assertIn("MasterData.txt", archive.namelist())

    def test_graphql_catalogue_is_paginated(self):
        response = self.client.post(
            "/api/graphql",
            headers=self.auth,
            json={"query": "query GetServices($offset:Int){ medicalServices(offset:$offset){ totalCount edges { node { code } } } }", "variables": {"offset": 0}},
        )
        self.assertEqual(response.status_code, 200)
        services = response.json()["data"]["medicalServices"]
        self.assertLessEqual(len(services["edges"]), PAGE_SIZE)
        self.assertGreater(services["totalCount"], 0)

    def test_claim_and_mutation_log(self):
        mutation_id = "claim-test-1"
        create = self.client.post(
            "/api/graphql",
            headers=self.auth,
            json={"query": "mutation CreateClaim($input:CreateClaimMutationInput!){createClaim(input:$input){clientMutationId internalId}}", "variables": {"input": {"clientMutationId": mutation_id, "code": "CLM001", "source": "MOB"}}},
        )
        self.assertEqual(create.status_code, 200)
        check = self.client.post(
            "/api/graphql",
            headers=self.auth,
            json={"query": "query CheckMutation($clientMutationId:String){mutationLogs(clientMutationId:$clientMutationId){edges{node{status error}}}}", "variables": {"clientMutationId": mutation_id}},
        )
        self.assertEqual(check.json()["data"]["mutationLogs"]["edges"][0]["node"]["status"], 0)

    def test_renewal_requires_apk_uuid_contract(self):
        response = self.client.post(
            "/api/graphql",
            headers=self.auth,
            json={"query": "mutation RenewPolicy($input:RenewPolicyMutationInput!){renewPolicy(input:$input){clientMutationId}}", "variables": {"input": {"chfId": "123"}}},
        )
        self.assertIn("Expected input.uuid", response.json()["data"]["errors"])

    def test_commission_requires_legacy_spelling(self):
        response = self.client.post(
            "/rest/api/policy/commissions",
            headers=dict(self.auth, **{"api-version": "3"}),
            json={"enrolment_officer_code": "EO1", "month": 11, "year": 2026, "insurance_product_code": "CSU"},
        )
        self.assertEqual(response.status_code, 422)


if __name__ == "__main__":
    unittest.main()
