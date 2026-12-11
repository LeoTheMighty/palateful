"""Reports router (ugcrb1): report a user, recipe or recipe book.

Reports are feedback-inbox rows (`category = 'report'`); see
`api/v1/report/create_report.py` (not `reports/`: .gitignore ignores
every `reports/` directory).
"""

from api.v1.report import CreateReport
from dependencies import get_async_database, get_current_user_async
from fastapi import APIRouter, Depends
from utils.models.user import User
from utils.services.async_database import AsyncDatabase

report_router = APIRouter(prefix="/reports", tags=["reports"])


@report_router.post("")
async def create_report(
    params: CreateReport.Params,
    user: User = Depends(get_current_user_async),
    database: AsyncDatabase = Depends(get_async_database),
):
    """Report a user or their content to the Palateful team."""
    return await CreateReport.call(params=params, user=user, database=database)
