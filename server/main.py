"""Park Smart's on-site HTTP API."""

from fastapi import FastAPI, HTTPException, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse

from . import auth, bookings, staff

app = FastAPI(title="Park Smart", docs_url=None, redoc_url=None)
app.include_router(auth.router)
app.include_router(bookings.router)
app.include_router(staff.router)


@app.exception_handler(RequestValidationError)
async def invalid_input(request: Request, exc: RequestValidationError):
    # Validation messages may include passwords or tokens from the request.
    return JSONResponse(status_code=422, content={"detail": "invalid_input"})


@app.get("/health")
def health(conn: auth.Database):
    if not conn.execute("SELECT 1 FROM lots WHERE id = 'demo'").fetchone():
        raise HTTPException(503, "lot_unavailable")
    return {"status": "ok"}
