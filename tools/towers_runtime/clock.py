"""datetime.now(), datetime.utcnow() and date.today() that follow the lesson clock.

check_runner.LessonClock moves time.time forward when the code waits. This module makes the
datetime classes read the same clock, so a token that lives 15 minutes expires after
sleep(900) or lab.advance(minutes=15) in every check, on every Mac.
"""

import datetime as _datetime
import time

_real_datetime = _datetime.datetime
_real_date = _datetime.date


class datetime(_real_datetime):  # noqa: N801 - it stands in for the real class name
    @classmethod
    def now(cls, tz=None):
        return cls.fromtimestamp(time.time(), tz)

    @classmethod
    def utcnow(cls):
        return cls.fromtimestamp(time.time(), _datetime.timezone.utc).replace(tzinfo=None)

    @classmethod
    def today(cls):
        return cls.fromtimestamp(time.time())


class date(_real_date):  # noqa: N801
    @classmethod
    def today(cls):
        return cls.fromtimestamp(time.time())


datetime.__module__ = date.__module__ = "datetime"
datetime.__qualname__, date.__qualname__ = "datetime", "date"


def install():
    _datetime.datetime = datetime
    _datetime.date = date
