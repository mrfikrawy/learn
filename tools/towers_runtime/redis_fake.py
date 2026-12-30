"""Redis in memory, behind the real redis-py client.

The lessons create redis.Redis(...) as they would at work. install() swaps that class for a
subclass of the real one whose execute_command answers from memory instead of a socket. Every
command method, argument check, encoding rule and reply parser is still redis-py's own, so the
lesson meets the real client's interface. Expiry follows the lesson clock (time.time).

Only the commands the lessons use, and their close relatives, are here. Any other command
raises redis.ResponseError with a plain message, the way a server would refuse it.
"""

import fnmatch
import math
import time

import redis
from redis.client import EMPTY_RESPONSE, NEVER_DECODE

OK = b"OK"
WRONGTYPE = "WRONGTYPE Operation against a key holding the wrong kind of value"

# One store per database number, shared by every client in the process, like one server.
DATABASES = {}
state = {"offline": False}


def database(number):
    return DATABASES.setdefault(number, {})


class Entry:
    __slots__ = ("kind", "value", "expires")

    def __init__(self, kind, value):
        self.kind, self.value, self.expires = kind, value, None


def number(raw, kind=int):
    try:
        return kind(raw.decode() if isinstance(raw, bytes) else raw)
    except (TypeError, ValueError):
        if kind is int:
            raise redis.ResponseError("value is not an integer or out of range") from None
        raise redis.ResponseError("value is not a valid float") from None


def score_text(value):
    if value == math.inf:
        return b"inf"
    if value == -math.inf:
        return b"-inf"
    text = repr(float(value))
    return (text[:-2] if text.endswith(".0") else text).encode()


def bound(raw):
    """A ZRANGEBYSCORE limit: 5, (5, -inf or +inf. Returns (value, exclusive)."""
    text = raw.decode() if isinstance(raw, bytes) else str(raw)
    exclusive = text.startswith("(")
    text = text[1:] if exclusive else text
    if text in ("-inf", "+inf", "inf"):
        return (-math.inf if text == "-inf" else math.inf), exclusive
    return number(text, float), exclusive


def inside(score, low, high):
    (lo, lo_ex), (hi, hi_ex) = low, high
    above = score > lo if lo_ex else score >= lo
    below = score < hi if hi_ex else score <= hi
    return above and below


def window(items, start, stop):
    count = len(items)
    start, stop = int(start), int(stop)
    if start < 0:
        start = max(count + start, 0)
    if stop < 0:
        stop = count + stop
    return items[start : stop + 1] if start <= stop else []


class Engine:
    def __init__(self, db):
        self.db = db

    # ----- keys -----

    def live(self, key):
        entry = self.db.get(key)
        if entry and entry.expires is not None and entry.expires <= time.time():
            del self.db[key]
            return None
        return entry

    def get_entry(self, key, kind, create=None):
        entry = self.live(key)
        if entry is None:
            if create is None:
                return None
            entry = self.db[key] = Entry(kind, create())
        if entry.kind != kind:
            raise redis.ResponseError(WRONGTYPE)
        return entry

    def keys_now(self):
        return [k for k in list(self.db) if self.live(k)]

    def run(self, name, args):
        handler = getattr(self, "c_" + name.lower().replace(" ", "_"), None)
        if handler is None:
            raise redis.ResponseError(f"unknown command '{name}': the lesson's Redis runs in memory and does not have it")
        return handler(*args)

    def c_ping(self, *message):
        return message[0] if message else b"PONG"

    def c_echo(self, message):
        return message

    def c_select(self, index):
        return OK

    def c_dbsize(self):
        return len(self.keys_now())

    def c_flushdb(self, *options):
        self.db.clear()
        return OK

    def c_flushall(self, *options):
        for db in DATABASES.values():
            db.clear()
        return OK

    def c_del(self, *keys):
        return sum(1 for k in keys if self.live(k) and self.db.pop(k, None))

    c_unlink = c_del

    def c_exists(self, *keys):
        return sum(1 for k in keys if self.live(k))

    def c_type(self, key):
        entry = self.live(key)
        return (entry.kind if entry else "none").encode()

    def c_keys(self, pattern=b"*"):
        pat = pattern.decode()
        return [k for k in self.keys_now() if fnmatch.fnmatchcase(k.decode(), pat)]

    def c_scan(self, cursor, *options):
        pattern, kind = b"*", None
        it = iter(options)
        for word in it:
            word = word.upper()
            if word == b"MATCH":
                pattern = next(it)
            elif word == b"COUNT":
                next(it)
            elif word == b"TYPE":
                kind = next(it).decode()
        found = [k for k in self.c_keys(pattern) if kind is None or self.db[k].kind == kind]
        return [b"0", found]

    def c_rename(self, source, target):
        entry = self.live(source)
        if entry is None:
            raise redis.ResponseError("no such key")
        self.db[target] = self.db.pop(source)
        return OK

    def c_expire(self, key, seconds, *flags):
        return self.c_pexpire(key, number(seconds) * 1000, *flags)

    def c_pexpire(self, key, ms, *flags):
        entry = self.live(key)
        if entry is None:
            return 0
        ms = number(ms)
        flag = flags[0].upper() if flags else b""
        if flag == b"NX" and entry.expires is not None:
            return 0
        if flag == b"XX" and entry.expires is None:
            return 0
        entry.expires = time.time() + ms / 1000
        if entry.expires <= time.time():
            del self.db[key]
        return 1

    def c_expireat(self, key, when, *flags):
        entry = self.live(key)
        if entry is None:
            return 0
        entry.expires = float(number(when))
        return 1

    def c_persist(self, key):
        entry = self.live(key)
        if entry is None or entry.expires is None:
            return 0
        entry.expires = None
        return 1

    def c_pttl(self, key):
        entry = self.live(key)
        if entry is None:
            return -2
        if entry.expires is None:
            return -1
        return max(0, round((entry.expires - time.time()) * 1000))

    def c_ttl(self, key):
        ms = self.c_pttl(key)
        return ms if ms < 0 else math.ceil(ms / 1000)

    # ----- strings -----

    def c_get(self, key):
        entry = self.get_entry(key, "string")
        return entry.value if entry else None

    def c_set(self, key, value, *options):
        it = iter(options)
        expires, nx, xx, get, keep = None, False, False, False, False
        for word in it:
            word = word.upper()
            if word == b"EX":
                expires = time.time() + number(next(it))
            elif word == b"PX":
                expires = time.time() + number(next(it)) / 1000
            elif word == b"EXAT":
                expires = float(number(next(it)))
            elif word == b"PXAT":
                expires = number(next(it)) / 1000
            elif word == b"NX":
                nx = True
            elif word == b"XX":
                xx = True
            elif word == b"GET":
                get = True
            elif word == b"KEEPTTL":
                keep = True
        old = self.live(key)
        if get and old is not None and old.kind != "string":
            raise redis.ResponseError(WRONGTYPE)
        previous = old.value if old else None
        if (nx and old is not None) or (xx and old is None):
            return previous if get else None
        entry = Entry("string", value)
        entry.expires = old.expires if keep and old else expires
        self.db[key] = entry
        return previous if get else OK

    def c_setex(self, key, seconds, value):
        return self.c_set(key, value, b"EX", seconds)

    def c_psetex(self, key, ms, value):
        return self.c_set(key, value, b"PX", ms)

    def c_setnx(self, key, value):
        return 1 if self.c_set(key, value, b"NX") == OK else 0

    def c_getset(self, key, value):
        return self.c_set(key, value, b"GET")

    def c_getdel(self, key):
        value = self.c_get(key)
        self.db.pop(key, None)
        return value

    def c_mget(self, *keys):
        return [self.c_get(k) if (e := self.live(k)) and e.kind == "string" else None for k in keys]

    def c_mset(self, *pairs):
        for k, v in zip(pairs[::2], pairs[1::2]):
            self.c_set(k, v)
        return OK

    def c_append(self, key, value):
        entry = self.get_entry(key, "string", lambda: b"")
        entry.value += value
        return len(entry.value)

    def c_strlen(self, key):
        value = self.c_get(key)
        return len(value) if value else 0

    def c_incrby(self, key, amount):
        entry = self.get_entry(key, "string", lambda: b"0")
        result = number(entry.value) + number(amount)
        entry.value = str(result).encode()
        return result

    def c_incr(self, key):
        return self.c_incrby(key, 1)

    def c_decr(self, key):
        return self.c_incrby(key, -1)

    def c_decrby(self, key, amount):
        return self.c_incrby(key, -number(amount))

    def c_incrbyfloat(self, key, amount):
        entry = self.get_entry(key, "string", lambda: b"0")
        entry.value = score_text(number(entry.value, float) + number(amount, float))
        return entry.value

    # ----- hashes -----

    def c_hset(self, key, *pairs):
        entry = self.get_entry(key, "hash", dict)
        added = 0
        for field, value in zip(pairs[::2], pairs[1::2]):
            added += field not in entry.value
            entry.value[field] = value
        return added

    def c_hmset(self, key, *pairs):
        self.c_hset(key, *pairs)
        return OK

    def c_hsetnx(self, key, field, value):
        entry = self.get_entry(key, "hash", dict)
        if field in entry.value:
            return 0
        entry.value[field] = value
        return 1

    def c_hget(self, key, field):
        entry = self.get_entry(key, "hash")
        return entry.value.get(field) if entry else None

    def c_hmget(self, key, *fields):
        entry = self.get_entry(key, "hash")
        return [entry.value.get(f) if entry else None for f in fields]

    def c_hgetall(self, key):
        entry = self.get_entry(key, "hash")
        return [x for pair in (entry.value.items() if entry else []) for x in pair]

    def c_hkeys(self, key):
        entry = self.get_entry(key, "hash")
        return list(entry.value) if entry else []

    def c_hvals(self, key):
        entry = self.get_entry(key, "hash")
        return list(entry.value.values()) if entry else []

    def c_hlen(self, key):
        entry = self.get_entry(key, "hash")
        return len(entry.value) if entry else 0

    def c_hexists(self, key, field):
        entry = self.get_entry(key, "hash")
        return int(bool(entry and field in entry.value))

    def c_hdel(self, key, *fields):
        entry = self.get_entry(key, "hash")
        if not entry:
            return 0
        gone = sum(1 for f in fields if entry.value.pop(f, None) is not None)
        if not entry.value:
            del self.db[key]
        return gone

    def c_hincrby(self, key, field, amount):
        entry = self.get_entry(key, "hash", dict)
        result = number(entry.value.get(field, b"0")) + number(amount)
        entry.value[field] = str(result).encode()
        return result

    def c_hincrbyfloat(self, key, field, amount):
        entry = self.get_entry(key, "hash", dict)
        entry.value[field] = score_text(number(entry.value.get(field, b"0"), float) + number(amount, float))
        return entry.value[field]

    # ----- lists -----

    def c_lpush(self, key, *values):
        entry = self.get_entry(key, "list", list)
        for v in values:
            entry.value.insert(0, v)
        return len(entry.value)

    def c_rpush(self, key, *values):
        entry = self.get_entry(key, "list", list)
        entry.value.extend(values)
        return len(entry.value)

    def pop(self, key, count, front):
        entry = self.get_entry(key, "list")
        if not entry:
            return None
        n = 1 if count is None else number(count)
        taken = [entry.value.pop(0 if front else -1) for _ in range(min(n, len(entry.value)))]
        if not entry.value:
            del self.db[key]
        return taken if count is not None else (taken[0] if taken else None)

    def c_lpop(self, key, count=None):
        return self.pop(key, count, True)

    def c_rpop(self, key, count=None):
        return self.pop(key, count, False)

    def c_lrange(self, key, start, stop):
        entry = self.get_entry(key, "list")
        return window(entry.value, start, stop) if entry else []

    def c_llen(self, key):
        entry = self.get_entry(key, "list")
        return len(entry.value) if entry else 0

    def c_lindex(self, key, index):
        entry = self.get_entry(key, "list")
        try:
            return entry.value[number(index)] if entry else None
        except IndexError:
            return None

    def c_ltrim(self, key, start, stop):
        entry = self.get_entry(key, "list")
        if entry:
            entry.value[:] = window(entry.value, start, stop)
            if not entry.value:
                del self.db[key]
        return OK

    # ----- sets -----

    def c_sadd(self, key, *members):
        entry = self.get_entry(key, "set", set)
        before = len(entry.value)
        entry.value.update(members)
        return len(entry.value) - before

    def c_srem(self, key, *members):
        entry = self.get_entry(key, "set")
        if not entry:
            return 0
        gone = sum(1 for m in members if m in entry.value and not entry.value.discard(m))
        if not entry.value:
            del self.db[key]
        return gone

    def c_smembers(self, key):
        entry = self.get_entry(key, "set")
        return sorted(entry.value) if entry else []

    def c_sismember(self, key, member):
        entry = self.get_entry(key, "set")
        return int(bool(entry and member in entry.value))

    def c_scard(self, key):
        entry = self.get_entry(key, "set")
        return len(entry.value) if entry else 0

    # ----- sorted sets -----

    def ordered(self, entry, reverse=False):
        items = sorted(entry.value.items(), key=lambda kv: (kv[1], kv[0]))
        return items[::-1] if reverse else items

    @staticmethod
    def reply(items, withscores):
        if withscores:
            return [x for member, score in items for x in (member, score_text(score))]
        return [member for member, _ in items]

    def c_zadd(self, key, *args):
        flags, i = set(), 0
        while i < len(args) and args[i].upper() in (b"NX", b"XX", b"GT", b"LT", b"CH", b"INCR"):
            flags.add(args[i].upper())
            i += 1
        entry = self.get_entry(key, "zset", dict)
        added = changed = 0
        pairs = args[i:]
        for raw, member in zip(pairs[::2], pairs[1::2]):
            score = number(raw, float)
            old = entry.value.get(member)
            if (b"NX" in flags and old is not None) or (b"XX" in flags and old is None):
                continue
            if b"INCR" in flags:
                score += old or 0
            if old is not None and ((b"GT" in flags and score <= old) or (b"LT" in flags and score >= old)):
                continue
            if old is None:
                added += 1
            if old != score:
                changed += 1
            entry.value[member] = score
            if b"INCR" in flags:
                return score_text(score)
        return changed if b"CH" in flags else added

    def c_zincrby(self, key, amount, member):
        entry = self.get_entry(key, "zset", dict)
        entry.value[member] = entry.value.get(member, 0.0) + number(amount, float)
        return score_text(entry.value[member])

    def c_zscore(self, key, member):
        entry = self.get_entry(key, "zset")
        score = entry.value.get(member) if entry else None
        return None if score is None else score_text(score)

    def c_zcard(self, key):
        entry = self.get_entry(key, "zset")
        return len(entry.value) if entry else 0

    def c_zrem(self, key, *members):
        entry = self.get_entry(key, "zset")
        if not entry:
            return 0
        gone = sum(1 for m in members if entry.value.pop(m, None) is not None)
        if not entry.value:
            del self.db[key]
        return gone

    def c_zrank(self, key, member, *options):
        entry = self.get_entry(key, "zset")
        if not entry or member not in entry.value:
            return None
        return [m for m, _ in self.ordered(entry)].index(member)

    def c_zrevrank(self, key, member, *options):
        entry = self.get_entry(key, "zset")
        if not entry or member not in entry.value:
            return None
        return [m for m, _ in self.ordered(entry, True)].index(member)

    def c_zcount(self, key, low, high):
        entry = self.get_entry(key, "zset")
        lo, hi = bound(low), bound(high)
        return sum(1 for s in (entry.value.values() if entry else []) if inside(s, lo, hi))

    def by_score(self, entry, low, high, reverse, limit):
        lo, hi = bound(low), bound(high)
        items = [kv for kv in self.ordered(entry, reverse) if inside(kv[1], lo, hi)]
        if limit:
            offset, count = limit
            items = items[offset:] if count < 0 else items[offset : offset + count]
        return items

    def c_zrange(self, key, start, stop, *options):
        words = [o.upper() if isinstance(o, bytes) else o for o in options]
        withscores, rev, byscore = b"WITHSCORES" in words, b"REV" in words, b"BYSCORE" in words
        limit = None
        if b"LIMIT" in words:
            i = words.index(b"LIMIT")
            limit = (number(options[i + 1]), number(options[i + 2]))
        if b"BYLEX" in words:
            raise redis.ResponseError("BYLEX is not available in the lesson's in-memory Redis")
        entry = self.get_entry(key, "zset")
        if not entry:
            return []
        if byscore:
            low, high = (stop, start) if rev else (start, stop)
            return self.reply(self.by_score(entry, low, high, rev, limit), withscores)
        return self.reply(window(self.ordered(entry, rev), number(start), number(stop)), withscores)

    def c_zrevrange(self, key, start, stop, *options):
        return self.c_zrange(key, start, stop, b"REV", *options)

    def c_zrangebyscore(self, key, low, high, *options):
        return self.c_zrange(key, low, high, b"BYSCORE", *options)

    def c_zrevrangebyscore(self, key, high, low, *options):
        return self.c_zrange(key, high, low, b"BYSCORE", b"REV", *options)

    def c_zremrangebyscore(self, key, low, high):
        entry = self.get_entry(key, "zset")
        if not entry:
            return 0
        lo, hi = bound(low), bound(high)
        gone = [m for m, s in entry.value.items() if inside(s, lo, hi)]
        for m in gone:
            del entry.value[m]
        if not entry.value:
            del self.db[key]
        return len(gone)

    def c_zremrangebyrank(self, key, start, stop):
        entry = self.get_entry(key, "zset")
        if not entry:
            return 0
        gone = window(self.ordered(entry), number(start), number(stop))
        for m, _ in gone:
            del entry.value[m]
        return len(gone)


def encode_args(encoder, args):
    return [encoder.encode(a) for a in args]


def decode_reply(encoder, value):
    if isinstance(value, list):
        return [decode_reply(encoder, v) for v in value]
    return encoder.decode(value) if isinstance(value, bytes) else value


class FakeRedis(redis.Redis):
    """The real redis.Redis client with the socket replaced by memory."""

    def __init__(self, *args, **kwargs):
        kwargs["protocol"] = 2  # the reply parsers below are the RESP2 ones
        super().__init__(*args, **kwargs)
        self._db_number = int(self.connection_pool.connection_kwargs.get("db", 0) or 0)

    def execute_command(self, *args, **options):
        if state["offline"]:
            raise redis.ConnectionError("Error 111 connecting to localhost:6379. Connection refused.")
        name = args[0]
        encoder = self.get_encoder()
        raw = encode_args(encoder, args[1:])
        options.pop("keys", None)
        never_decode = options.pop(NEVER_DECODE, False)
        options.pop(EMPTY_RESPONSE, None)
        command = name.decode() if isinstance(name, bytes) else str(name)
        result = Engine(database(self._db_number)).run(command, raw)
        if not never_decode:
            result = decode_reply(encoder, result)
        callback = self.response_callbacks.get(command.upper()) or self.response_callbacks.get(command)
        return callback(result, **options) if callback else result

    def pipeline(self, transaction=True, shard_hint=None):
        return FakePipeline(self)

    def close(self):
        pass


class FakePipeline(FakeRedis):
    """Queues commands and runs them on execute(), as a pipeline does."""

    def __init__(self, client):
        self.__dict__.update(client.__dict__)
        self._queue = []

    def execute_command(self, *args, **options):
        self._queue.append((args, options))
        return self

    def execute(self, raise_on_error=True):
        queue, self._queue = self._queue, []
        results = []
        for args, options in queue:
            try:
                results.append(FakeRedis.execute_command(self, *args, **options))
            except redis.ResponseError as error:
                if raise_on_error:
                    raise
                results.append(error)
        return results

    def multi(self):
        pass

    def watch(self, *names):
        return True

    def unwatch(self):
        return True

    def reset(self):
        self._queue = []

    def __len__(self):
        return len(self._queue)

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.reset()


def install():
    redis.Redis = FakeRedis
    redis.StrictRedis = FakeRedis
    redis.client.Redis = FakeRedis
    redis.client.StrictRedis = FakeRedis
    redis.from_url = FakeRedis.from_url
