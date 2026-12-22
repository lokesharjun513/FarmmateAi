import json
from datetime import date, timedelta
from uuid import uuid4

import pytest

from app.modules.crop_recommendation.parser import (
    RecommendationParser,
)

from app.shared.exceptions import ValidationError


FARM_ID = uuid4()

FUTURE_DATE = date.today() + timedelta(days=20)


def parse_with_today(parser, response, **kwargs):
    """Parser calls always state the farm-local reference date."""

    kwargs.setdefault("today", date.today())

    return parser.parse(response, **kwargs)


def valid_ai_response():

    return {
        "recommended_sowing_date": FUTURE_DATE.isoformat(),
        "recommended_crops": [
            {
                "crop_name": "Rice",
                "confidence": 95,
                "reason": "Suitable for the current farming conditions.",
            },
            {
                "crop_name": "Maize",
                "confidence": 80,
                "reason": "Good alternative under the current conditions.",
            },
            {
                "crop_name": "Groundnut",
                "confidence": 70,
                "reason": "Reasonable option if soil conditions are suitable.",
            },
        ],
    }


def response_text():

    return json.dumps(
        valid_ai_response(),
    )


def test_parse_success():

    parser = RecommendationParser()

    result = parse_with_today(parser,
        response_text(),
        farm_id=FARM_ID,
    )

    assert result.farm_id == FARM_ID
    assert result.recommended_sowing_date == FUTURE_DATE
    assert len(result.recommended_crops) == 3
    assert result.recommended_crops[0].crop_name == "Rice"


def test_parse_requires_reference_date():

    parser = RecommendationParser()

    with pytest.raises(
        ValidationError,
        match="farm-local reference date",
    ):
        parser.parse(
            response_text(),
            farm_id=FARM_ID,
        )


def test_parse_preserves_all_fields():

    parser = RecommendationParser()

    result = parse_with_today(parser,
        response_text(),
        farm_id=FARM_ID,
    )

    first = result.recommended_crops[0]

    assert first.crop_name == "Rice"
    assert first.confidence == 95
    assert (
        first.reason
        == "Suitable for the current farming conditions."
    )


def test_parse_preserves_farm_id():

    parser = RecommendationParser()

    result = parse_with_today(parser,
        response_text(),
        farm_id=FARM_ID,
    )

    assert result.farm_id == FARM_ID


def test_parse_json_code_fence():

    parser = RecommendationParser()

    response = (
        "```json\n"
        + response_text()
        + "\n```"
    )

    result = parse_with_today(parser,
        response,
        farm_id=FARM_ID,
    )

    assert len(result.recommended_crops) == 3


def test_parse_generic_code_fence():

    parser = RecommendationParser()

    response = (
        "```\n"
        + response_text()
        + "\n```"
    )

    result = parse_with_today(parser,
        response,
        farm_id=FARM_ID,
    )

    assert len(result.recommended_crops) == 3


def test_parse_handles_whitespace():

    parser = RecommendationParser()

    response = (
        "   \n"
        + response_text()
        + "\n   "
    )

    result = parse_with_today(parser,
        response,
        farm_id=FARM_ID,
    )

    assert result.recommended_sowing_date == FUTURE_DATE


@pytest.mark.parametrize(
    "response",
    [
        "",
        "   ",
        None,
    ],
)
def test_parse_empty_response_fails(
    response,
):

    parser = RecommendationParser()

    with pytest.raises(ValidationError):

        parse_with_today(parser,
            response,
            farm_id=FARM_ID,
        )


@pytest.mark.parametrize(
    "response",
    [
        "{invalid json}",
        "This is not JSON",
        "{'recommended_crops': []}",
    ],
)
def test_parse_invalid_json_fails(
    response,
):

    parser = RecommendationParser()

    with pytest.raises(ValidationError):

        parse_with_today(parser,
            response,
            farm_id=FARM_ID,
        )


@pytest.mark.parametrize(
    "response",
    [
        "[]",
        '"hello"',
        "123",
        "null",
    ],
)
def test_parse_non_object_json_fails(
    response,
):

    parser = RecommendationParser()

    with pytest.raises(ValidationError):

        parse_with_today(parser,
            response,
            farm_id=FARM_ID,
        )


def test_parse_missing_sowing_date_fails():

    data = valid_ai_response()

    data.pop("recommended_sowing_date")

    parser = RecommendationParser()

    with pytest.raises(ValidationError):

        parse_with_today(parser,
            json.dumps(data),
            farm_id=FARM_ID,
        )


def test_parse_invalid_sowing_date_type_fails():

    data = valid_ai_response()

    data["recommended_sowing_date"] = 123

    parser = RecommendationParser()

    with pytest.raises(ValidationError):

        parse_with_today(parser,
            json.dumps(data),
            farm_id=FARM_ID,
        )


def test_parse_invalid_sowing_date_length_fails():

    data = valid_ai_response()

    data["recommended_sowing_date"] = "2026"

    parser = RecommendationParser()

    with pytest.raises(ValidationError):

        parse_with_today(parser,
            json.dumps(data),
            farm_id=FARM_ID,
        )


def test_parse_missing_recommendations_fails():

    data = valid_ai_response()

    data.pop("recommended_crops")

    parser = RecommendationParser()

    with pytest.raises(ValidationError):

        parse_with_today(parser,
            json.dumps(data),
            farm_id=FARM_ID,
        )

def test_parse_accepts_one_or_two_recommendations():

    for count in (1, 2):

        data = valid_ai_response()

        data["recommended_crops"] = data[
            "recommended_crops"
        ][:count]

        parser = RecommendationParser()

        result = parse_with_today(parser,
            json.dumps(data),
            farm_id=FARM_ID,
        )

        assert len(result.recommended_crops) == count


@pytest.mark.parametrize(
    "count",
    [0, 4, 5],
)
def test_parse_rejects_empty_or_oversized_recommendations(
    count,
):

    base_crops = valid_ai_response()[
        "recommended_crops"
    ]

    if count == 0:

        crops = []

    else:

        crops = base_crops + [
            {
                "crop_name": f"Crop {i}",
                "confidence": 50,
                "reason": "Alternative crop.",
            }
            for i in range(count - 3)
        ]

    data = valid_ai_response()

    data["recommended_crops"] = crops

    parser = RecommendationParser()

    with pytest.raises(ValidationError):

        parse_with_today(parser,
            json.dumps(data),
            farm_id=FARM_ID,
        )


def test_parse_missing_crop_name_fails():

    data = valid_ai_response()

    data["recommended_crops"][0].pop(
        "crop_name",
    )

    parser = RecommendationParser()

    with pytest.raises(ValidationError):

        parse_with_today(parser,
            json.dumps(data),
            farm_id=FARM_ID,
        )


def test_parse_missing_confidence_fails():

    data = valid_ai_response()

    data["recommended_crops"][0].pop(
        "confidence",
    )

    parser = RecommendationParser()

    with pytest.raises(ValidationError):

        parse_with_today(parser,
            json.dumps(data),
            farm_id=FARM_ID,
        )


def test_parse_invalid_confidence_fails():

    data = valid_ai_response()

    data["recommended_crops"][0]["confidence"] = 101

    parser = RecommendationParser()

    with pytest.raises(ValidationError):

        parse_with_today(parser,
            json.dumps(data),
            farm_id=FARM_ID,
        )


def test_parse_missing_reason_fails():

    data = valid_ai_response()

    data["recommended_crops"][0].pop(
        "reason",
    )

    parser = RecommendationParser()

    with pytest.raises(ValidationError):

        parse_with_today(parser,
            json.dumps(data),
            farm_id=FARM_ID,
        )


def test_parse_invalid_recommendation_object_fails():

    data = valid_ai_response()

    data["recommended_crops"][0] = "Rice"

    parser = RecommendationParser()

    with pytest.raises(ValidationError):

        parse_with_today(parser,
            json.dumps(data),
            farm_id=FARM_ID,
        )


def test_parse_rejects_non_string_response():

    parser = RecommendationParser()

    with pytest.raises(ValidationError):

        parse_with_today(parser,
            123,
            farm_id=FARM_ID,
        )


def test_clean_response_without_code_fence():

    parser = RecommendationParser()

    result = parser._clean_response(
        response_text(),
    )

    assert result == response_text()


# ============================================================
# SOWING DATE VALIDATION
# ============================================================


def test_parse_rejects_outdated_sowing_date():

    data = valid_ai_response()

    data["recommended_sowing_date"] = (
        date.today() - timedelta(days=120)
    ).isoformat()

    parser = RecommendationParser()

    with pytest.raises(ValidationError):

        parse_with_today(parser,
            json.dumps(data),
            farm_id=FARM_ID,
        )


def test_parse_rejects_far_future_sowing_date():

    data = valid_ai_response()

    data["recommended_sowing_date"] = (
        date.today() + timedelta(days=400)
    ).isoformat()

    parser = RecommendationParser()

    with pytest.raises(ValidationError):

        parse_with_today(parser,
            json.dumps(data),
            farm_id=FARM_ID,
        )


def test_parse_rejects_non_iso_sowing_date():

    data = valid_ai_response()

    data["recommended_sowing_date"] = "20-08-2026"

    parser = RecommendationParser()

    with pytest.raises(ValidationError):

        parse_with_today(parser,
            json.dumps(data),
            farm_id=FARM_ID,
        )


def test_parse_uses_planned_sowing_date_when_ai_date_missing():

    data = valid_ai_response()

    data.pop("recommended_sowing_date")

    planned = date.today() - timedelta(days=30)

    parser = RecommendationParser()

    result = parse_with_today(parser,
        json.dumps(data),
        farm_id=FARM_ID,
        sowing_date=planned,
    )

    assert result.recommended_sowing_date == planned


def test_parse_uses_planned_sowing_date_over_ai_date():

    data = valid_ai_response()

    data["recommended_sowing_date"] = (
        date.today() + timedelta(days=90)
    ).isoformat()

    planned = date.today() - timedelta(days=15)

    parser = RecommendationParser()

    result = parse_with_today(parser,
        json.dumps(data),
        farm_id=FARM_ID,
        sowing_date=planned,
    )

    assert result.recommended_sowing_date == planned


def test_parse_allows_historical_planned_sowing_date():

    data = valid_ai_response()

    planned = date.today() - timedelta(days=200)

    parser = RecommendationParser()

    result = parse_with_today(parser,
        json.dumps(data),
        farm_id=FARM_ID,
        sowing_date=planned,
    )

    assert result.recommended_sowing_date == planned


def test_parse_preserves_optional_season():

    data = valid_ai_response()

    data["recommended_crops"][0]["season"] = "Rabi"

    parser = RecommendationParser()

    result = parse_with_today(parser,
        json.dumps(data),
        farm_id=FARM_ID,
    )

    assert result.recommended_crops[0].season == "Rabi"
    assert result.recommended_crops[1].season is None


def test_parse_ignores_invalid_season():

    data = valid_ai_response()

    data["recommended_crops"][0]["season"] = "x" * 50

    parser = RecommendationParser()

    result = parse_with_today(parser,
        json.dumps(data),
        farm_id=FARM_ID,
    )

    assert result.recommended_crops[0].season is None

def test_parse_duplicate_crop_names_fails():
    parser = RecommendationParser()

    data = valid_ai_response()
    data["recommended_crops"][1]["crop_name"] = "  rice  "

    with pytest.raises(
        ValidationError,
        match="duplicate crop recommendations",
    ):
        parse_with_today(parser,
            json.dumps(data),
            farm_id=FARM_ID,
        )
