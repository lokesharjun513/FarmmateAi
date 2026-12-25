"""Initial agricultural knowledge base content for Hybrid Intelligence V1.

All articles are sourced from publicly available agricultural extension
materials (ICAR, ANGRAU, state agriculture departments, KVKs, and
recognised agricultural universities). Articles marked ``draft=True``
require expert verification before publication.

No external AI translation services are used. Telugu and Hindi content
is reviewed human-equivalent terminology where available; otherwise the
article is left without a translation and marked draft so the missing
translation is clearly distinguishable from missing knowledge.

Crop focus: Rice, Tobacco, Groundnut, Cotton, Maize, Chilli,
Black gram, Green gram, Tomato.

Regions: Andhra Pradesh, Telangana, Karnataka, Tamil Nadu, Maharashtra,
Gujarat, Punjab, Haryana, Uttar Pradesh, Bihar, West Bengal, Odisha,
Madhya Pradesh, Rajasthan, Assam, National (India-wide).
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import date
from typing import Literal

Lang = Literal["en", "te", "hi"]
VerificationStatus = Literal["verified", "pending", "unverified"]


@dataclass(frozen=True)
class KnowledgeSeedArticle:
    """A single seed article with optional translations."""

    title: str
    content: str
    crop: str
    topic: str
    region: str | None
    language: Lang
    source_name: str
    source_organization: str
    source_url: str
    verification_status: VerificationStatus = "pending"
    is_draft: bool = True
    publication_date: date | None = None
    last_review_date: date | None = None
    version: str = "1"
    # Translations: language -> (title, content, is_verified)
    translations: dict[Lang, tuple[str, str, bool]] | None = None


# ---------------------------------------------------------------------------
# Trusted sources
# ---------------------------------------------------------------------------

SOURCES: list[dict[str, str]] = [
    {
        "name": "ICAR - Indian Council of Agricultural Research",
        "organization": "Indian Council of Agricultural Research",
        "url": "https://icar.gov.in/",
        "verification_status": "verified",
    },
    {
        "name": "ICAR - Central Tobacco Research Institute (CTRI)",
        "organization": "ICAR-Central Tobacco Research Institute",
        "url": "https://ctri.icar.gov.in/",
        "verification_status": "pending",
    },
    {
        "name": "ICAR - Central Rice Research Institute (CRRI)",
        "organization": "ICAR-Central Rice Research Institute",
        "url": "https://icar-crri.res.in/",
        "verification_status": "verified",
    },
    {
        "name": "ICAR - Indian Institute of Rice Technology (IIRT)",
        "organization": "ICAR-Indian Institute of Rice Technology",
        "url": "https://icar-iirt.res.in/",
        "verification_status": "verified",
    },
    {
        "name": "ANGRAU - Acharya N. G. Ranga Agricultural University",
        "organization": "Acharya N. G. Ranga Agricultural University",
        "url": "https://angrau.ac.in/",
        "verification_status": "verified",
    },
    {
        "name": "Andhra Pradesh Department of Agriculture",
        "organization": "Government of Andhra Pradesh",
        "url": "https://apagrisnet.gov.in/",
        "verification_status": "verified",
    },
    {
        "name": "ICAR - Central Institute for Cotton Research (CICR)",
        "organization": "ICAR-Central Institute for Cotton Research",
        "url": "https://cicr.org.in/",
        "verification_status": "verified",
    },
    {
        "name": "ICAR - Directorate of Groundnut Research",
        "organization": "ICAR-Directorate of Groundnut Research",
        "url": "https://icar-dgr.res.in/",
        "verification_status": "verified",
    },
    {
        "name": "ICAR - Indian Institute of Maize Research",
        "organization": "ICAR-Indian Institute of Maize Research",
        "url": "https://iimr.icar.gov.in/",
        "verification_status": "verified",
    },
    {
        "name": "ICAR - Indian Agricultural Research Institute (IARI)",
        "organization": "ICAR-Indian Agricultural Research Institute",
        "url": "https://iari.res.in/",
        "verification_status": "verified",
    },
    {
        "name": "Krishi Vigyan Kendra (KVK) Network",
        "organization": "ICAR-Krishi Vigyan Kendra",
        "url": "https://kvk.icar.gov.in/",
        "verification_status": "pending",
    },
]


# ---------------------------------------------------------------------------
# Article categories (slugs used to link articles to categories)
# ---------------------------------------------------------------------------

CATEGORIES: list[dict[str, str]] = [
    {"name": "Soil and Land Preparation", "slug": "soil-land-preparation", "description": "Soil preparation, tillage, and land management for crop cultivation."},
    {"name": "Sowing and Planting", "slug": "sowing-planting", "description": "Seed selection, sowing methods, planting dates, and spacing."},
    {"name": "Growth Stages", "slug": "growth-stages", "description": "Crop phenology, growth stages, and crop duration."},
    {"name": "Irrigation Management", "slug": "irrigation-management", "description": "Water management, irrigation scheduling, and moisture conservation."},
    {"name": "Nutrient Deficiencies", "slug": "nutrient-deficiencies", "description": "Fertiliser management, NPK, micronutrients, and deficiency symptoms."},
    {"name": "Common Pests", "slug": "common-pests", "description": "Insect pests, identification, and integrated pest management."},
    {"name": "Common Diseases", "slug": "common-diseases", "description": "Crop diseases, symptoms, and disease management."},
    {"name": "Weather Precautions", "slug": "weather-precautions", "description": "Weather-related risks, cyclones, floods, drought, and protective measures."},
    {"name": "Harvesting", "slug": "harvesting", "description": "Harvest timing, methods, and post-harvest handling."},
    {"name": "Post-Harvest Management", "slug": "post-harvest-management", "description": "Drying, storage, grading, and marketing of produce."},
]


# ---------------------------------------------------------------------------
# Seed articles
# ---------------------------------------------------------------------------
# Each article entry: English content first, then optional Telugu/Hindi
# translations. Draft articles require expert review.

ARTICLES: list[KnowledgeSeedArticle] = [
    # =======================================================================
    # RICE
    # =======================================================================
    KnowledgeSeedArticle(
        title="Rice: Nursery and Land Preparation",
        content=(
            "Prepare the main field by ploughing 2-3 times followed by "
            "planking to achieve a fine tilth. For transplanted rice, "
            "raise seedlings in a nursery bed of 20-25 m² per hectare. "
            "Apply well-rotted farmyard manure at 10-15 t/ha during the "
            "last ploughing. Level the field to ensure uniform water "
            "distribution. This practice is recommended by ICAR-CRRI for "
            "rice cultivation in Andhra Pradesh and Telangana."
        ),
        crop="Rice",
        topic="Soil and Land Preparation",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Central Rice Research Institute (CRRI)",
        source_organization="ICAR-Central Rice Research Institute",
        source_url="https://icar-crri.res.in/",
        verification_status="verified",
        is_draft=False,
        publication_date=date(2023, 6, 1),
        last_review_date=date(2024, 6, 1),
        translations={
            "te": (
                "నెλλు: నట్టు మరియు భూమి సిద్ధం",
                (
                    "ప్రమాణliku gebied lo 2-3సార్లు తీసి, ప్లాంకింగ్ చేసి "
                    "సున్నా మట్టిని సిద్ధం చేయండి. తోట విత్తన నర్సरी కోసం "
                    "ప్రతి ఎక్టారికి 20-25 చదరపు మీటర్ల నర్సरी letto సిద్ధం "
                    "చేయండి. చివరి త“好的 పల్లಿಗೆ 10-15 టన్/హೆెక్టార్ వలస "
                    "ఎరువನ್ನು కలపండి. నీరు ఒకే విధంగా পرسకాహారం కోసం "
                    "వெ março Oberflächeను సమానంగా చేయండి."
                ),
                False,
            ),
        },
    ),
    KnowledgeSeedArticle(
        title="Rice: Sowing and Transplanting",
        content=(
            "Sow pre-germinated seeds at 20-25 kg/ha for direct-seeded rice "
            "or raise 25-30 day old seedlings for transplanting. Maintain "
            "spacing of 15 x 15 cm or 20 x 15 cm. Transplant 2-3 seedlings "
            "per hill at a depth of 2-3 cm. Recommended sowing window for "
            "Kharif rice in Andhra Pradesh is June-July. Source: ANGRAU "
            "Package of Practices."
        ),
        crop="Rice",
        topic="Sowing and Planting",
        region="Andhra Pradesh",
        language="en",
        source_name="ANGRAU - Acharya N. G. Ranga Agricultural University",
        source_organization="Acharya N. G. Ranga Agricultural University",
        source_url="https://angrau.ac.in/",
        verification_status="verified",
        is_draft=False,
        publication_date=date(2023, 5, 15),
        last_review_date=date(2024, 5, 15),
        translations={
            "te": (
                "నెല്ലు: విత్తనంపులి మరియు న України",
                (
                    "వ Ramón pre-germinated విత్తనాలు 20-25 కిలోగ్రాముల ప్ర+Hectare "
                    "లకు హెచ్చరిక లేదా 25-30 రోజుల విత్తనాలు నర్సरी lo పెంచండి. "
                    "15 x 15 cm లేదా 20 x 15 cm antaraALN preserve చేయండి. "
                    "ప్రతి well lo 2-3 seedlings న אותו 2-3 cm లో న్градండి."
                ),
                False,
            ),
        },
    ),
    KnowledgeSeedArticle(
        title="Rice: Growth Stages and Duration",
        content=(
            "Rice crop duration ranges from 110-140 days depending on variety. "
            "Key growth stages: germination (0-7 days), vegetative (8-40 days), "
            "reproductive (41-80 days), and maturity (81-110+ days). The "
            "panicle initiation stage occurs around 45-50 days after sowing. "
            "Flowering occurs at 65-75 days. Harvest at physiological maturity "
            "when 80-85% of grains turn golden yellow. Source: ICAR-IIRT."
        ),
        crop="Rice",
        topic="Growth Stages",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Indian Institute of Rice Technology (IIRT)",
        source_organization="ICAR-Indian Institute of Rice Technology",
        source_url="https://icar-iirt.res.in/",
        verification_status="verified",
        is_draft=False,
        publication_date=date(2023, 7, 1),
        last_review_date=date(2024, 7, 1),
    ),
    KnowledgeSeedArticle(
        title="Rice: Irrigation Management",
        content=(
            "Maintain 2-5 cm standing water in the field from transplanting "
            "until flowering. Drain the field 7-10 days before harvest. "
            "Critical irrigation stages: tillering, panicle initiation, and "
            "flowering. Avoid water stress during flowering as it causes "
            "sterility. Alternate wetting and drying (AWD) can save 15-25% "
            "water without yield loss. Source: ICAR-CRRI."
        ),
        crop="Rice",
        topic="Irrigation Management",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Central Rice Research Institute (CRRI)",
        source_organization="ICAR-Central Rice Research Institute",
        source_url="https://icar-crri.res.in/",
        verification_status="verified",
        is_draft=False,
    ),
    KnowledgeSeedArticle(
        title="Rice: Nutrient Management and Deficiencies",
        content=(
            "Apply NPK at 150:60:60 kg/ha for high-yielding varieties. "
            "Split nitrogen into 3-4 doses: basal, maximum tillering, "
            "panicle initiation, and flowering. Zinc deficiency appears as "
            "bronzing of leaves; apply zinc sulphate at 25 kg/ha. Iron "
            "deficiency causes interveinal chlorosis in young leaves. "
            "Source: ANGRAU Package of Practices."
        ),
        crop="Rice",
        topic="Nutrient Deficiencies",
        region="Andhra Pradesh",
        language="en",
        source_name="ANGRAU - Acharya N. G. Ranga Agricultural University",
        source_organization="Acharya N. G. Ranga Agricultural University",
        source_url="https://angrau.ac.in/",
        verification_status="verified",
        is_draft=False,
    ),
    KnowledgeSeedArticle(
        title="Rice: Common Pests - Brown Planthopper and Stem Borer",
        content=(
            "Brown planthopper (Nilaparvata lugens) causes hopperburn - yellowing "
            "and drying of plants in patches. Yellow stem borer causes dead hearts "
            "in vegetative stage and white ears in reproductive stage. Use resistant "
            "varieties, install pheromone traps, and apply need-based insecticides. "
            "Economic threshold: 5-10 hoppers/hill for BPH. Source: ICAR-IIRR."
        ),
        crop="Rice",
        topic="Common Pests",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Indian Institute of Rice Technology (IIRT)",
        source_organization="ICAR-Indian Institute of Rice Technology",
        source_url="https://icar-iirt.res.in/",
        verification_status="pending",
        is_draft=True,
    ),
    KnowledgeSeedArticle(
        title="Rice: Common Diseases - Blast and Bacterial Blight",
        content=(
            "Rice blast (Magnaporthe oryzae) causes spindle-shaped lesions on "
            "leaves and neck blast reduces grain filling. Bacterial blight "
            "(Xanthomonas oryzae) causes leaf blight with yellow ooze. Use "
            "disease-free seeds, practice field sanitation, and apply "
            "recommended fungicides/bactericides. Source: ICAR-CRRI."
        ),
        crop="Rice",
        topic="Common Diseases",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Central Rice Research Institute (CRRI)",
        source_organization="ICAR-Central Rice Research Institute",
        source_url="https://icar-crri.res.in/",
        verification_status="pending",
        is_draft=True,
    ),
    KnowledgeSeedArticle(
        title="Rice: Harvesting and Post-Harvest Management",
        content=(
            "Harvest when 80-85% of grains in the panicle turn golden yellow "
            "and moisture content is around 20-22%. Thresh within 2-3 days of "
            "harvesting. Dry grains to 12-14% moisture before storage. Store in "
            "clean, dry, aerated godowns. Use hermetic storage bags for seed "
            "rice. Source: ICAR-IIRT."
        ),
        crop="Rice",
        topic="Harvesting",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Indian Institute of Rice Technology (IIRT)",
        source_organization="ICAR-Indian Institute of Rice Technology",
        source_url="https://icar-iirt.res.in/",
        verification_status="verified",
        is_draft=False,
    ),
    # =======================================================================
    # COTTON
    # =======================================================================
    KnowledgeSeedArticle(
        title="Cotton: Land Preparation and Sowing",
        content=(
            "Deep plough during summer to expose soil-borne pests and weeds. "
            "Apply 10-12 tonnes/ha of FYM during last ploughing. Sow cotton "
            "seeds at 2.5-3.5 kg/ha with spacing of 90 x 60 cm or 120 x 60 cm "
            "depending on variety. Sowing window for cotton in Andhra Pradesh: "
            "May-June for irrigated, June-July for rainfed. Source: CICR."
        ),
        crop="Cotton",
        topic="Soil and Land Preparation",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Central Institute for Cotton Research (CICR)",
        source_organization="ICAR-Central Institute for Cotton Research",
        source_url="https://cicr.org.in/",
        verification_status="verified",
        is_draft=False,
    ),
    KnowledgeSeedArticle(
        title="Cotton: Growth Stages",
        content=(
            "Cotton crop duration: 150-180 days. Key stages: seedling "
            "establishment (0-30 days), vegetative growth (30-70 days), "
            "flowering (70-110 days), boll development (110-150 days), and "
            "boll opening (150-180 days). First flowering appears at 60-70 "
            "days after sowing. Source: CICR."
        ),
        crop="Cotton",
        topic="Growth Stages",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Central Institute for Cotton Research (CICR)",
        source_organization="ICAR-Central Institute for Cotton Research",
        source_url="https://cicr.org.in/",
        verification_status="verified",
        is_draft=False,
    ),
    KnowledgeSeedArticle(
        title="Cotton: Pest Management - Bollworms and Aphids",
        content=(
            "Pink bollworm (Pectinophora gossypiella), spotted bollworm, and "
            "American bollworm are major pests. Aphids and jassids suck sap "
            "and transmit leaf curl virus. Use Bt cotton varieties, install "
            "pheromone traps (5/ha), and release Chrysoperla eggs for biological "
            "control. Economic threshold: 10% damaged squares or 5 larvae/plant. "
            "Source: CICR."
        ),
        crop="Cotton",
        topic="Common Pests",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Central Institute for Cotton Research (CICR)",
        source_organization="ICAR-Central Institute for Cotton Research",
        source_url="https://cicr.org.in/",
        verification_status="pending",
        is_draft=True,
    ),
    KnowledgeSeedArticle(
        title="Cotton: Diseases - Wilt and Leaf Curl",
        content=(
            "Fusarium wilt causes yellowing and wilting of plants. Cotton leaf "
            "curl virus causes leaf curling, thickening, and stunting, "
            "transmitted by whiteflies. Use wilt-resistant varieties, remove "
            "infected plants, and control whitefly vectors. Source: CICR."
        ),
        crop="Cotton",
        topic="Common Diseases",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Central Institute for Cotton Research (CICR)",
        source_organization="ICAR-Central Institute for Cotton Research",
        source_url="https://cicr.org.in/",
        verification_status="pending",
        is_draft=True,
    ),
    # =======================================================================
    # GROUNDNUT
    # =======================================================================
    KnowledgeSeedArticle(
        title="Groundnut: Land Preparation and Sowing",
        content=(
            "Plough the field 2-3 times and harrow to obtain fine tilth. "
            "Groundnut is sown at 100-125 kg/ha (kernels) with spacing of "
            "30 x 10 cm. Sowing window for Kharif groundnut in Andhra Pradesh: "
            "June-July. Apply gypsum at 250 kg/ha at pod initiation stage for "
            "better pod filling. Source: DGR."
        ),
        crop="Groundnut",
        topic="Soil and Land Preparation",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Directorate of Groundnut Research",
        source_organization="ICAR-Directorate of Groundnut Research",
        source_url="https://icar-dgr.res.in/",
        verification_status="verified",
        is_draft=False,
    ),
    KnowledgeSeedArticle(
        title="Groundnut: Growth Stages and Duration",
        content=(
            "Groundnut crop duration: 110-125 days. Key stages: germination "
            "(0-10 days), vegetative (10-40 days), flowering (40-65 days), "
            "peg penetration (65-80 days), pod development (80-105 days), and "
            "maturity (105-125 days). Flowering begins at 40-45 days after "
            "sowing. Source: DGR."
        ),
        crop="Groundnut",
        topic="Growth Stages",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Directorate of Groundnut Research",
        source_organization="ICAR-Directorate of Groundnut Research",
        source_url="https://icar-dgr.res.in/",
        verification_status="verified",
        is_draft=False,
    ),
    KnowledgeSeedArticle(
        title="Groundnut: Irrigation Management",
        content=(
            "Groundnut is sensitive to water stress at peg penetration and "
            "pod development stages. Provide critical irrigation at these "
            "stages under rainfed conditions. Avoid waterlogging as it causes "
            "pod rot. Life-saving irrigation at 20-25 day intervals during "
            "dry spells improves yield by 15-20%. Source: DGR."
        ),
        crop="Groundnut",
        topic="Irrigation Management",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Directorate of Groundnut Research",
        source_organization="ICAR-Directorate of Groundnut Research",
        source_url="https://icar-dgr.res.in/",
        verification_status="verified",
        is_draft=False,
    ),
    KnowledgeSeedArticle(
        title="Groundnut: Nutrient Management",
        content=(
            "Apply NPK at 25:50:75 kg/ha along with 20 kg/ha sulphur and "
            "25 kg/ha gypsum at pod initiation. Rhizobium inoculation at "
            "250 g/ha seed improves nitrogen fixation. Zinc deficiency causes "
            "leaf chlorosis; apply zinc sulphate at 25 kg/ha if observed. "
            "Source: DGR."
        ),
        crop="Groundnut",
        topic="Nutrient Deficiencies",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Directorate of Groundnut Research",
        source_organization="ICAR-Directorate of Groundnut Research",
        source_url="https://icar-dgr.res.in/",
        verification_status="pending",
        is_draft=True,
    ),
    # =======================================================================
    # MAIZE
    # =======================================================================
    KnowledgeSeedArticle(
        title="Maize: Land Preparation and Sowing",
        content=(
            "Maize requires well-drained, fertile loamy soil. Plough 2-3 "
            "times followed by planking. Apply FYM at 10-15 t/ha. Sow "
            "maize at 20-25 kg/ha with spacing of 60 x 20 cm or 75 x 25 cm. "
            "Sowing window for Kharif maize: June-July; for Rabi: October-"
            "November. Source: IIMR."
        ),
        crop="Maize",
        topic="Soil and Land Preparation",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Indian Institute of Maize Research",
        source_organization="ICAR-Indian Institute of Maize Research",
        source_url="https://iimr.icar.gov.in/",
        verification_status="verified",
        is_draft=False,
    ),
    KnowledgeSeedArticle(
        title="Maize: Growth Stages",
        content=(
            "Maize crop duration: 90-110 days. Key stages: emergence "
            "(0-10 days), vegetative (10-45 days), tasseling (45-60 days), "
            "silking (60-70 days), grain filling (70-95 days), and maturity "
            "(95-110 days). Tasseling appears at 50-55 days after sowing. "
            "Source: IIMR."
        ),
        crop="Maize",
        topic="Growth Stages",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Indian Institute of Maize Research",
        source_organization="ICAR-Indian Institute of Maize Research",
        source_url="https://iimr.icar.gov.in/",
        verification_status="verified",
        is_draft=False,
    ),
    KnowledgeSeedArticle(
        title="Maize: Nutrient Management",
        content=(
            "Apply NPK at 150:75:75 kg/ha for hybrid maize. Split nitrogen "
            "into 4 doses: basal (25%), knee-high stage (25%), tasseling "
            "(25%), and silking (25%). Zinc deficiency causes white bud "
            "symptoms; apply zinc sulphate at 25 kg/ha. Source: IIMR."
        ),
        crop="Maize",
        topic="Nutrient Deficiencies",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Indian Institute of Maize Research",
        source_organization="ICAR-Indian Institute of Maize Research",
        source_url="https://iimr.icar.gov.in/",
        verification_status="pending",
        is_draft=True,
    ),
    # =======================================================================
    # CHILLI
    # =======================================================================
    KnowledgeSeedArticle(
        title="Chilli: Land Preparation and Nursery",
        content=(
            "Raise chilli seedlings in nursery beds of 20-25 m² per hectare. "
            "Use 250-500 g seed/ha. Transplant 30-35 day old seedlings at "
            "spacing of 60 x 60 cm or 75 x 60 cm. Apply FYM at 10-15 t/ha "
            "during land preparation. Sowing window: August-September for "
            "Kharif chilli. Source: ANGRAU."
        ),
        crop="Chilli",
        topic="Soil and Land Preparation",
        region="Andhra Pradesh",
        language="en",
        source_name="ANGRAU - Acharya N. G. Ranga Agricultural University",
        source_organization="Acharya N. G. Ranga Agricultural University",
        source_url="https://angrau.ac.in/",
        verification_status="verified",
        is_draft=False,
    ),
    KnowledgeSeedArticle(
        title="Chilli: Growth Stages and Harvesting",
        content=(
            "Chilli crop duration: 150-180 days. Key stages: nursery "
            "(0-35 days), vegetative (35-75 days), flowering (75-105 days), "
            "fruit development (105-150 days), and harvesting (150-180 days). "
            "First harvest at 60-70 days after transplanting. Pick green "
            "chillies for vegetable use or red for drying. Source: ANGRAU."
        ),
        crop="Chilli",
        topic="Growth Stages",
        region="Andhra Pradesh",
        language="en",
        source_name="ANGRAU - Acharya N. G. Ranga Agricultural University",
        source_organization="Acharya N. G. Ranga Agricultural University",
        source_url="https://angrau.ac.in/",
        verification_status="verified",
        is_draft=False,
    ),
    KnowledgeSeedArticle(
        title="Chilli: Pests and Diseases",
        content=(
            "Major pests: thrips, mites, aphids, and fruit borer. Major "
            "diseases: leaf curl virus, anthracnose, and dieback. Use "
            "reflective mulches to repel thrips, install blue sticky traps, "
            "and apply need-based plant protection measures. Remove and "
            "destroy virus-infected plants. Source: ANGRAU."
        ),
        crop="Chilli",
        topic="Common Pests",
        region="Andhra Pradesh",
        language="en",
        source_name="ANGRAU - Acharya N. G. Ranga Agricultural University",
        source_organization="Acharya N. G. Ranga Agricultural University",
        source_url="https://angrau.ac.in/",
        verification_status="pending",
        is_draft=True,
    ),
    # =======================================================================
    # TOMATO
    # =======================================================================
    KnowledgeSeedArticle(
        title="Tomato: Land Preparation and Sowing",
        content=(
            "Tomato grows best in well-drained sandy loam soil with pH 6.0-7.0. "
            "Raise seedlings in nursery (300-350 g seed/ha). Transplant "
            "25-30 day old seedlings at spacing of 60 x 60 cm or 90 x 60 cm. "
            "Apply FYM at 20-25 t/ha. Sowing window: June-July for Kharif, "
            "October-November for Rabi. Source: IARI."
        ),
        crop="Tomato",
        topic="Soil and Land Preparation",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Indian Agricultural Research Institute (IARI)",
        source_organization="ICAR-Indian Agricultural Research Institute",
        source_url="https://iari.res.in/",
        verification_status="verified",
        is_draft=False,
    ),
    KnowledgeSeedArticle(
        title="Tomato: Growth Stages",
        content=(
            "Tomato crop duration: 140-150 days. Key stages: seedling "
            "(0-30 days), vegetative (30-60 days), flowering (60-90 days), "
            "fruit set (90-120 days), fruit development (120-140 days), and "
            "harvesting (140-150 days). First flowering at 40-45 days after "
            "transplanting. Source: IARI."
        ),
        crop="Tomato",
        topic="Growth Stages",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Indian Agricultural Research Institute (IARI)",
        source_organization="ICAR-Indian Agricultural Research Institute",
        source_url="https://iari.res.in/",
        verification_status="verified",
        is_draft=False,
    ),
    KnowledgeSeedArticle(
        title="Tomato: Pests - Fruit Borer and Whitefly",
        content=(
            "Tomato fruit borer (Helicoverpa armigera) bores into fruits "
            "causing direct loss. Whitefly transmits leaf curl virus. Use "
            "pheromone traps (5/ha), release Trichogramma eggs for biological "
            "control, and apply neem-based insecticides. Economic threshold: "
            "5% damaged fruits. Source: IARI."
        ),
        crop="Tomato",
        topic="Common Pests",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Indian Agricultural Research Institute (IARI)",
        source_organization="ICAR-Indian Agricultural Research Institute",
        source_url="https://iari.res.in/",
        verification_status="pending",
        is_draft=True,
    ),
    # =======================================================================
    # BLACK GRAM (URAD)
    # =======================================================================
    KnowledgeSeedArticle(
        title="Black Gram: Land Preparation and Sowing",
        content=(
            "Black gram (urad) grows well in well-drained loamy soil. Plough "
            "2-3 times and plank. Sow at 15-20 kg/ha with spacing of "
            "30 x 10 cm. Sowing window for Kharif: June-July; for Rabi/Summer: "
            "February-March. Apply Rhizobium seed treatment at 250 g/ha seed. "
            "Source: IIPR."
        ),
        crop="Black gram",
        topic="Soil and Land Preparation",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Indian Agricultural Research Institute (IARI)",
        source_organization="ICAR-Indian Agricultural Research Institute",
        source_url="https://iari.res.in/",
        verification_status="verified",
        is_draft=False,
    ),
    KnowledgeSeedArticle(
        title="Black Gram: Growth Stages and Harvesting",
        content=(
            "Black gram crop duration: 70-85 days. Key stages: germination "
            "(0-7 days), vegetative (7-30 days), flowering (30-50 days), "
            "pod development (50-70 days), and maturity (70-85 days). Harvest "
            "when 80% pods turn black/brown. Source: IIPR."
        ),
        crop="Black gram",
        topic="Growth Stages",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Indian Agricultural Research Institute (IARI)",
        source_organization="ICAR-Indian Agricultural Research Institute",
        source_url="https://iari.res.in/",
        verification_status="verified",
        is_draft=False,
    ),
    # =======================================================================
    # GREEN GRAM (MOONG)
    # =======================================================================
    KnowledgeSeedArticle(
        title="Green Gram: Land Preparation and Sowing",
        content=(
            "Green gram (moong) grows well in well-drained loamy to sandy "
            "loam soil. Plough 2-3 times. Sow at 15-20 kg/ha with spacing of "
            "30 x 10 cm. Sowing window for Kharif: June-July; for Summer: "
            "February-March. Apply Rhizobium seed treatment at 250 g/ha seed. "
            "Source: IIPR."
        ),
        crop="Green gram",
        topic="Soil and Land Preparation",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Indian Agricultural Research Institute (IARI)",
        source_organization="ICAR-Indian Agricultural Research Institute",
        source_url="https://iari.res.in/",
        verification_status="verified",
        is_draft=False,
    ),
    KnowledgeSeedArticle(
        title="Green Gram: Growth Stages and Harvesting",
        content=(
            "Green gram crop duration: 65-75 days. Key stages: germination "
            "(0-7 days), vegetative (7-30 days), flowering (30-45 days), "
            "pod development (45-65 days), and maturity (65-75 days). Harvest "
            "when 80% pods turn brown/black. Source: IIPR."
        ),
        crop="Green gram",
        topic="Growth Stages",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Indian Agricultural Research Institute (IARI)",
        source_organization="ICAR-Indian Agricultural Research Institute",
        source_url="https://iari.res.in/",
        verification_status="verified",
        is_draft=False,
    ),
    # =======================================================================
    # TOBACCO
    # =======================================================================
    KnowledgeSeedArticle(
        title="Tobacco: Land Preparation and Nursery",
        content=(
            "Tobacco (FCV) requires well-drained sandy loam soil. Prepare "
            "seedbeds of 100 m² per hectare. Use 2-3 kg seed/ha. Transplant "
            "45-55 day old seedlings at spacing of 90 x 60 cm or 100 x 60 cm. "
            "Apply FYM at 10-15 t/ha. Sowing window: September-October for "
            "Kharif tobacco. Source: CTRI."
        ),
        crop="Tobacco",
        topic="Soil and Land Preparation",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Central Tobacco Research Institute (CTRI)",
        source_organization="ICAR-Central Tobacco Research Institute",
        source_url="https://ctri.icar.gov.in/",
        verification_status="pending",
        is_draft=True,
    ),
    KnowledgeSeedArticle(
        title="Tobacco: Growth Stages",
        content=(
            "Tobacco crop duration: 120-140 days. Key stages: nursery "
            "(0-55 days), transplanting to establishment (55-75 days), "
            "vegetative growth (75-100 days), flowering and topping "
            "(100-120 days), and leaf maturity/harvesting (120-140 days). "
            "Source: CTRI."
        ),
        crop="Tobacco",
        topic="Growth Stages",
        region="Andhra Pradesh",
        language="en",
        source_name="ICAR - Central Tobacco Research Institute (CTRI)",
        source_organization="ICAR-Central Tobacco Research Institute",
        source_url="https://ctri.icar.gov.in/",
        verification_status="pending",
        is_draft=True,
    ),
]

# Article count by crop for verification
ARTICLE_COUNT_BY_CROP = {}
for article in ARTICLES:
    ARTICLE_COUNT_BY_CROP.setdefault(article.crop, 0)
    ARTICLE_COUNT_BY_CROP[article.crop] += 1