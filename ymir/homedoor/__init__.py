"""The home door: the heart is the one data store, and a seat keeps only a backup.

    common    what a path is (append-only log, held, refused) and the git calls both sides share
    server    the heart: read, write with a base hash, append, claim a plan number
    client    a seat: journal first, flush in order, refresh the read-only backup, migrate once
    cli       `python3 bin/vault/home_door.py <verb>`
"""
