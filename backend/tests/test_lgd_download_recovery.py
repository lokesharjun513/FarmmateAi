from unittest.mock import Mock

import pytest
import requests

from scripts import download_lgd_dataset as lgd


@pytest.mark.parametrize("paginated", [False, True])
def test_transient_failure_retries_without_duplicating_records(
    paginated, tmp_path, monkeypatch
):
    records = [{"stateCode": 1}]
    response = Mock()
    response.json.return_value = {"total": 1, "records": records}
    get = Mock(side_effect=[requests.Timeout(), response])
    delays = []
    monkeypatch.setattr(lgd.requests, "get", get)
    monkeypatch.setattr(lgd.time, "sleep", delays.append)
    monkeypatch.setattr(lgd, "PARTIAL_FILE", tmp_path / "partial.jsonl")

    if paginated:
        assert lgd._download_all_records() == records
    else:
        assert lgd._make_request(0, 1)["records"] == records
    assert get.call_count == 2
    assert lgd.RETRY_BACKOFF[0] in delays
    assert not lgd.PARTIAL_FILE.exists()
