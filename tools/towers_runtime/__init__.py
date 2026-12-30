"""Support code that check_runner.py loads before a lesson runs.

- console: one console for stdout and stderr, so a log handler made by the lesson still
  reaches capture().
- redis_fake: Redis in memory, behind the real redis-py client, so lessons run with no server.
- clock: moves datetime.now() with the lesson clock.
"""
