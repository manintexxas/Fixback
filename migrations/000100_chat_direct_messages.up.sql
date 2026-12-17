BEGIN;

-- Version 000100 reserves a separate migration slot for the Chat feature.
-- Direct-message relationships use immutable users.id UUIDs only. Usernames
-- remain mutable display attributes resolved at read time.

CREATE TABLE public.chat_conversations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    participant_low_id UUID NOT NULL REFERENCES public.users(id) ON DELETE RESTRICT,
    participant_high_id UUID NOT NULL REFERENCES public.users(id) ON DELETE RESTRICT,
    participant_low_read_at TIMESTAMPTZ NULL,
    participant_high_read_at TIMESTAMPTZ NULL,
    last_message_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),

    CONSTRAINT chat_conversations_distinct_participants_chk
        CHECK (participant_low_id <> participant_high_id),
    CONSTRAINT chat_conversations_canonical_pair_chk
        CHECK (participant_low_id < participant_high_id),
    CONSTRAINT chat_conversations_pair_uq
        UNIQUE (participant_low_id, participant_high_id)
);

CREATE TABLE public.chat_messages (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    conversation_id UUID NOT NULL REFERENCES public.chat_conversations(id) ON DELETE CASCADE,
    sender_id UUID NOT NULL REFERENCES public.users(id) ON DELETE RESTRICT,
    client_message_id VARCHAR(128) NOT NULL,
    body TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),

    CONSTRAINT chat_messages_client_message_id_chk
        CHECK (char_length(client_message_id) BETWEEN 8 AND 128
            AND client_message_id = btrim(client_message_id)),
    CONSTRAINT chat_messages_body_chk
        CHECK (char_length(body) BETWEEN 1 AND 4000 AND body = btrim(body)),
    CONSTRAINT chat_messages_sender_idempotency_uq
        UNIQUE (conversation_id, sender_id, client_message_id)
);

CREATE INDEX chat_conversations_low_activity_idx
    ON public.chat_conversations (participant_low_id, last_message_at DESC NULLS LAST, created_at DESC, id DESC);
CREATE INDEX chat_conversations_high_activity_idx
    ON public.chat_conversations (participant_high_id, last_message_at DESC NULLS LAST, created_at DESC, id DESC);
CREATE INDEX chat_messages_conversation_order_idx
    ON public.chat_messages (conversation_id, created_at DESC, id DESC);
CREATE INDEX chat_messages_sender_order_idx
    ON public.chat_messages (sender_id, created_at DESC, id DESC);

COMMENT ON TABLE public.chat_conversations IS
    'One private direct conversation per unordered pair of active user UUIDs. Usernames are display attributes, never relationship keys.';
COMMENT ON COLUMN public.chat_conversations.participant_low_id IS
    'Canonical lower UUID participant key. Never replace with username.';
COMMENT ON COLUMN public.chat_conversations.participant_high_id IS
    'Canonical higher UUID participant key. Never replace with username.';
COMMENT ON TABLE public.chat_messages IS
    'Private direct messages. Sender ownership is represented by immutable users.id.';
COMMENT ON COLUMN public.chat_messages.client_message_id IS
    'Client-generated idempotency key scoped to conversation and sender.';

COMMIT;
