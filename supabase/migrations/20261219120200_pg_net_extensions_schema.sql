-- pg_net's functions live in the "net" schema either way; this only moves
-- the extension's own record out of public, as the security advisor asks.
drop extension if exists pg_net;
create extension pg_net with schema extensions;
