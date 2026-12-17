BEGIN;

CREATE TABLE public.user_connections (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    participant_low_id UUID NOT NULL
        REFERENCES public.users(id) ON DELETE CASCADE,
    participant_high_id UUID NOT NULL
        REFERENCES public.users(id) ON DELETE CASCADE,
    requested_by_user_id UUID NOT NULL
        REFERENCES public.users(id) ON DELETE CASCADE,
    status VARCHAR(16) NOT NULL DEFAULT 'PENDING',
    requested_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    accepted_at TIMESTAMPTZ NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),

    CONSTRAINT user_connections_distinct_pair_chk
        CHECK (participant_low_id <> participant_high_id),
    CONSTRAINT user_connections_canonical_pair_chk
        CHECK (participant_low_id < participant_high_id),
    CONSTRAINT user_connections_requester_pair_chk
        CHECK (requested_by_user_id IN (participant_low_id, participant_high_id)),
    CONSTRAINT user_connections_status_chk
        CHECK (status IN ('PENDING', 'CONNECTED', 'DISCONNECTED')),
    CONSTRAINT user_connections_accepted_at_chk
        CHECK (
            (status = 'PENDING' AND accepted_at IS NULL)
            OR (status = 'CONNECTED' AND accepted_at IS NOT NULL)
            OR status = 'DISCONNECTED'
        ),
    CONSTRAINT user_connections_pair_uq
        UNIQUE (participant_low_id, participant_high_id)
);

CREATE INDEX user_connections_low_connected_idx
    ON public.user_connections (participant_low_id, updated_at DESC)
    WHERE status = 'CONNECTED';
CREATE INDEX user_connections_high_connected_idx
    ON public.user_connections (participant_high_id, updated_at DESC)
    WHERE status = 'CONNECTED';
CREATE INDEX user_connections_incoming_pending_idx
    ON public.user_connections (participant_high_id, requested_at DESC)
    WHERE status = 'PENDING';

COMMENT ON TABLE public.user_connections IS
    'Authoritative symmetric user-to-user Connect relationships. EXP Connect Point fixtures are not relationship state.';
COMMENT ON COLUMN public.user_connections.requested_by_user_id IS
    'Account that initiated the current pending request. Participant UUIDs remain the immutable relationship keys.';
COMMENT ON COLUMN public.user_connections.status IS
    'PENDING request, CONNECTED relationship, or DISCONNECTED historical relationship. Existing Chat history is retained after disconnect.';

COMMIT;
