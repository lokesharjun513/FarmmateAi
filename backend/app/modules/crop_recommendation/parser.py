import json
from datetime import date, timedelta
from uuid import UUID

from app.modules.crop_recommendation.schemas import (
    CropRecommendationResponse,
    RecommendedCrop,
)

from app.shared.exceptions import ValidationError


class RecommendationParser:

    # ========================================================
    # PARSE AI RESPONSE
    # ========================================================

    def parse(
        self,
        response: str,
        *,
        farm_id: UUID,
        today: date | None = None,
        sowing_date: date | None = None,
    ) -> CropRecommendationResponse:

        # The reference date is always the farm-local calendar date
        # supplied by the caller. Never fall back to the server date.
        if today is None:

            raise ValidationError(
                "A farm-local reference date is required to validate "
                "crop recommendations."
            )

        cleaned_response = self._clean_response(
            response,
        )

        # ----------------------------------------------------
        # Parse JSON
        # ----------------------------------------------------

        try:

            data = json.loads(
                cleaned_response,
            )

        except json.JSONDecodeError as exc:

            raise ValidationError(
                "AI returned an invalid JSON response.",
            ) from exc

        # ----------------------------------------------------
        # Validate top-level JSON object
        # ----------------------------------------------------

        if not isinstance(data, dict):

            raise ValidationError(
                "AI recommendation response must be a JSON object.",
            )

        # ----------------------------------------------------
        # Validate sowing date
        #
        # The farmer's planned sowing date is the single source
        # of truth when it is provided. When it is not, the AI
        # date must be plausible relative to today: not stale
        # (a new crop cannot be sown months ago) and not absurdly
        # far in the future. An outdated date for a new crop is
        # rejected, never silently accepted.
        # ----------------------------------------------------

        recommended_sowing_date = self._parse_sowing_date(
            data,
            today=today,
            planned=sowing_date,
        )

        # ----------------------------------------------------
        # Validate recommendations
        # ----------------------------------------------------

        raw_recommendations = data.get(
            "recommended_crops",
        )

        if not isinstance(
            raw_recommendations,
            list,
        ):

            raise ValidationError(
                "AI recommendation list is invalid.",
            )

        # ----------------------------------------------------
        # FarmMate accepts 1–3 recommendations.
        #
        # The AI is asked for three candidates, but a shorter list
        # is accepted rather than rejected: an honest short list is
        # better than fabricating filler crops. A recommendation
        # must never be invented to pad the count.
        # ----------------------------------------------------

        if not 1 <= len(raw_recommendations) <= 3:

            raise ValidationError(
                "AI must return between one and three crop recommendations.",
            )

        recommendations: list[RecommendedCrop] = []

        # ----------------------------------------------------
        # Parse each crop
        # ----------------------------------------------------

        for index, crop in enumerate(
            raw_recommendations,
            start=1,
        ):

            if not isinstance(
                crop,
                dict,
            ):

                raise ValidationError(
                    f"AI recommendation #{index} is invalid.",
                )

            crop_name = crop.get(
                "crop_name",
            )

            confidence = crop.get(
                "confidence",
            )

            reason = crop.get(
                "reason",
            )

            season = crop.get(
                "season",
            )

            if not crop_name:

                raise ValidationError(
                    f"AI recommendation #{index} is missing crop name.",
                )

            if confidence is None:

                raise ValidationError(
                    f"AI recommendation #{index} is missing confidence.",
                )

            if not reason:

                raise ValidationError(
                    f"AI recommendation #{index} is missing reason.",
                )

            # Season is optional; accept only short valid strings.
            if season is not None and (
                not isinstance(season, str)
                or not season.strip()
                or len(season.strip()) > 20
            ):
                season = None
            elif isinstance(season, str):
                season = season.strip() or None

            try:

                recommendation = RecommendedCrop(
                    crop_name=str(crop_name).strip(),
                    confidence=confidence,
                    reason=str(reason).strip(),
                    season=season,
                )

            except Exception as exc:

                raise ValidationError(
                    f"AI recommendation #{index} contains invalid data.",
                ) from exc

            recommendations.append(
                recommendation,
            )

        # ----------------------------------------------------
        # Duplicate crops are not meaningful recommendations.
        # ----------------------------------------------------

        normalized_names = [
            item.crop_name.strip().lower()
            for item in recommendations
        ]

        if len(normalized_names) != len(set(normalized_names)):

            raise ValidationError(
                "AI returned duplicate crop recommendations.",
            )

        # ----------------------------------------------------
        # Final response validation
        # ----------------------------------------------------

        try:

            return CropRecommendationResponse(
                farm_id=farm_id,
                recommended_sowing_date=recommended_sowing_date,
                recommended_crops=recommendations,
            )

        except Exception as exc:

            raise ValidationError(
                "AI recommendation response contains invalid data.",
            ) from exc

    # ========================================================
    # PARSE SOWING DATE
    # ========================================================

    def _parse_sowing_date(
        self,
        data: dict,
        *,
        today: date,
        planned: date | None,
    ) -> date | None:

        raw = data.get(
            "recommended_sowing_date",
        )

        # The farmer's planned date supersedes whatever the AI
        # returned. It is the user's own choice, not an invented
        # replacement, so it is trusted as-is (historical dates
        # are allowed for already-planted crops).
        if planned is not None:
            return planned

        if not raw:

            raise ValidationError(
                "AI recommendation is missing the sowing date.",
            )

        if not isinstance(raw, str):

            raise ValidationError(
                "AI recommendation contains an invalid sowing date.",
            )

        raw = raw.strip()

        if len(raw) != 10:

            raise ValidationError(
                "AI recommendation contains an invalid sowing date.",
            )

        try:

            parsed = date.fromisoformat(raw)

        except ValueError as exc:

            raise ValidationError(
                "AI recommendation contains an invalid sowing date.",
            ) from exc

        earliest = today - timedelta(days=60)
        latest = today + timedelta(days=365)

        if not (earliest <= parsed <= latest):

            raise ValidationError(
                "AI recommended an outdated or invalid sowing date.",
            )

        return parsed

    # ========================================================
    # CLEAN AI RESPONSE
    # ========================================================

    def _clean_response(
        self,
        response: str,
    ) -> str:

        if not isinstance(
            response,
            str,
        ):

            raise ValidationError(
                "AI returned an invalid response.",
            )

        response = response.strip()

        if not response:

            raise ValidationError(
                "AI returned an empty response.",
            )

        # ----------------------------------------------------
        # Remove markdown code fences.
        #
        # Supports:
        #
        # ```json
        # {...}
        # ```
        #
        # and:
        #
        # ```
        # {...}
        # ```
        # ----------------------------------------------------

        if response.startswith("```json"):

            response = response[
                len("```json"):
            ].strip()

        elif response.startswith("```"):

            response = response[
                len("```"):
            ].strip()

        if response.endswith("```"):

            response = response[
                :-len("```")
            ].strip()

        return response
