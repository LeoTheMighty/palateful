"""rshred1 — keep registered RED artifacts out of default collection.

The registry and the full policy live in `tools/red-artifacts.txt`; the
loader lives in `utils.testing.red_registry`. See either for the
`PYTEST_RUN_RED=1` opt-in that drives an artifact from RED to GREEN.
"""

import os

# envspell1: declare the environment rather than inheriting the unset
# default. `utils.environment.is_recording_environment` treats an absent
# value as production — deliberately, so a config typo cannot silence a
# recorder — which means an undeclared test process starts exercising the
# 4xx audit writer and emitting its failure tracebacks into the suite log.
# `services/api/tests/conftest.py` has always done this; this suite had not.
os.environ.setdefault("ENVIRONMENT", "test")

from utils.testing.red_registry import collect_ignore_for  # noqa: E402

collect_ignore = collect_ignore_for(__file__)


import pytest  # noqa: E402

from utils.services.ai_consent import operator_ai_scope  # noqa: E402


def pytest_configure(config):
    config.addinivalue_line(
        "markers",
        "no_ai_scope: run without the suite's default operator AI scope "
        "(aicns1). Use it for any test that proves an entry point opens its "
        "own consent scope, or that unscoped egress is refused.",
    )


@pytest.fixture(autouse=True)
def _operator_ai_scope(request):
    """aicns1: extractor unit tests run as operator, the way the eval harness does.

    Every provider call now refuses outside a consent scope. The extractor
    tests here call those functions directly with a mocked client, so they get
    an operator scope by default. Entry points (the import tasks) open their own
    scope from the job owner, which nests over this one, so a task test still
    exercises the owner's consent. Tests marked `no_ai_scope` run with no scope
    at all: that is how the suite proves a task opens its own.
    """
    if request.node.get_closest_marker("no_ai_scope"):
        yield
        return
    with operator_ai_scope("utils test suite"):
        yield
