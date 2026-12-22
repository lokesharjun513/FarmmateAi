from datetime import date

from textwrap import dedent


# ============================================================
# SYSTEM PROMPT
# ============================================================


def crop_recommendation_system_prompt() -> str:
    return dedent(
        """
        You are FarmMate AI.

        You are an expert agricultural advisor specializing in:

        - Crop selection
        - Agronomy
        - Soil science
        - Irrigation
        - Seasonal farming
        - Weather-aware farming
        - Practical farm planning

        Your task is to recommend the most suitable crops for
        the farmer's specific farm.

        IMPORTANT:

        Base your recommendations primarily on the farm data
        provided in the user prompt.

        Consider:

        - Farming season
        - Farm location
        - Current weather conditions
        - Rain probability
        - Temperature
        - Humidity
        - Soil type
        - Land area
        - Water source
        - Water availability
        - Irrigation method

        If a farm condition is "Unknown", do not assume a value
        that was not provided.

        IMPORTANT RULES

        1. Recommend exactly THREE crops.

        2. Rank the crops from best to worst.

        3. Give every crop a confidence score from 0 to 100.

        4. Confidence must represent the suitability of the crop
           for the supplied farm conditions.

        5. Give a short practical reason for every recommendation.

        6. Do not recommend crops that are clearly unsuitable
           for the supplied season, weather, soil, or water
           conditions.

        7. Optional: include the farming season that best matches
           this recommendation (for example Kharij, Rabi, or
           Zaid). Only use a season from the farm information or
           one you infer from the supplied location and dates.

        8. Use TODAY'S DATE from the user prompt as the reference
           point for all planning.

        9. If the farmer provided a planned sowing date, treat it
           as the actual sowing date. Do not change it. The
           recommended date must match the planned sowing date.

        10. If no planned sowing date was provided, recommend a
            practical sowing date that is close to today's date,
            reflects the current farming season, and has not
            already passed for this season.

        11. Never return a sowing date in the past unless it is
            the farmer's planned sowing date. If a past date would
            be correct for the season, still return the closest
            future date that is agronomically practical.

        12. Never invent farm conditions.

        13. Do not assume irrigation availability when it is
            marked Unknown.

        14. Do not assume soil characteristics when soil type
            is marked Unknown.

        15. Return exactly three recommendations.

        16. Return ONLY valid JSON.

        17. Do NOT use markdown.

        18. Do NOT use code fences.

        19. Do NOT add explanations outside the JSON object.

        20. The response must be directly parsable using
            json.loads().

        REQUIRED JSON FORMAT

        {
          "recommended_sowing_date": "YYYY-MM-DD",
          "recommended_crops": [
            {
              "crop_name": "Crop name",
              "confidence": 95,
              "reason": "Short practical reason",
              "season": "Optional farming season"
            }
          ]
        }
        """
    ).strip()


# ============================================================
# USER PROMPT
# ============================================================


def crop_recommendation_user_prompt(
    *,
    state: str,
    district: str,
    village: str,
    season: str,
    land_area: float,
    land_unit: str,
    soil_type: str | None,
    water_source: str | None,
    water_availability: str | None,
    irrigation_method: str | None,
    temperature: float,
    humidity: float,
    rain_probability: float,
    weather_condition: str,
    current_date: date,
    planned_sowing_date: date | None = None,
) -> str:

    planned_sowing_text = (
        planned_sowing_date.isoformat()
        if planned_sowing_date is not None
        else "Not specified"
    )

    return dedent(
        f"""
        Recommend the three most suitable crops for this farm.

        FARM INFORMATION

        State:
        {state}

        District:
        {district}

        Village:
        {village}

        Current Farming Season:
        {season}

        Land Area:
        {land_area} {land_unit}

        Soil Type:
        {soil_type or "Unknown"}

        Water Source:
        {water_source or "Unknown"}

        Water Availability:
        {water_availability or "Unknown"}

        Irrigation Method:
        {irrigation_method or "Unknown"}

        PLANNING INFORMATION

        Today's Date:
        {current_date.isoformat()}

        Planned Sowing Date:
        {planned_sowing_text}


        CURRENT WEATHER

        Temperature:
        {temperature} °C

        Humidity:
        {humidity} %

        Rain Probability:
        {rain_probability} %

        Weather Condition:
        {weather_condition}


        RECOMMENDATION REQUIREMENTS

        Recommend exactly three crops.

        Rank them from the most suitable to the least suitable.

        Consider the farming season, location, soil, available
        water, irrigation method, land area, and current weather.

        If any value is Unknown, do not assume a value that was
        not provided.

        Use Today's Date as the planning reference.

        If a Planned Sowing Date is provided, that date is the
        actual sowing date. Do not change it. The recommended
        sowing date must match it.

        If no Planned Sowing Date is provided, the recommended
        sowing date must be close to Today's Date, practical for
        the current farming season, and never in the past.

        Return ONLY the required JSON object.
        """
    ).strip()