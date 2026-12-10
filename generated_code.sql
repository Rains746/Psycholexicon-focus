/* ============================================================
   Prompt Engineering Data Layer – PostgreSQL
   ============================================================ */

/* 1. USERS – stores basic authentication & usage limits            */
CREATE TABLE public.users (
    user_id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    username           TEXT UNIQUE NOT NULL,
    email              TEXT UNIQUE NOT NULL,
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    last_login         TIMESTAMPTZ,
    is_active          BOOLEAN NOT NULL DEFAULT true
);

/* 2. PROMPTS – original raw input from the user                    */
CREATE TABLE public.prompts (
    prompt_id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id            UUID NOT NULL REFERENCES public.users(user_id) ON DELETE CASCADE,
    raw_text           TEXT NOT NULL,
    submitted_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);

/* 3. PROMPT_VERSIONS – each refined version (clean, professional, etc.)  */
CREATE TABLE public.prompt_versions (
    version_id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    prompt_id          UUID NOT NULL REFERENCES public.prompts(prompt_id) ON DELETE CASCADE,
    version_type       TEXT NOT NULL,          -- 'clean', 'professional', 'advanced', etc.
    refined_text       TEXT NOT NULL,
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    metadata           JSONB DEFAULT '{}'::jsonb  -- e.g., intent, ambiguity flags
);

-- Ensure only one default (latest) version per type per prompt
CREATE UNIQUE INDEX ux_prompt_type_unique
    ON public.prompt_versions (prompt_id, version_type);

-- Indexes for efficient retrieval
CREATE INDEX idx_prompt_user
    ON public.prompts (user_id);

CREATE INDEX idx_prompt_version_prompt
    ON public.prompt_versions (prompt_id);

CREATE INDEX idx_prompt_version_type
    ON public.prompt_versions (version_type);

/* 4. PROMPT_ANALYSIS – optional storage for AI‑generated analysis   */
CREATE TABLE public.prompt_analysis (
    analysis_id        UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    prompt_id          UUID NOT NULL REFERENCES public.prompts(prompt_id) ON DELETE CASCADE,
    analysis_type      TEXT NOT NULL,        -- 'ambiguity', 'contradiction', etc.
    details            JSONB NOT NULL,
    analyzed_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);

/* 5. VIEWS – quick access to the latest version of each prompt    */
CREATE VIEW public.latest_prompt_versions AS
SELECT pv.prompt_id,
       pv.version_type,
       pv.refined_text,
       pv.created_at
FROM public.prompt_versions pv
JOIN (
    SELECT prompt_id, version_type, MAX(created_at) AS max_created
    FROM public.prompt_versions
    GROUP BY prompt_id, version_type
) mx
  ON pv.prompt_id = mx.prompt_id
 AND pv.version_type = mx.version_type
 AND pv.created_at = mx.max_created;

/* 6. STORED PROCEDURE – insert a raw prompt and create a clean version   */
CREATE OR REPLACE FUNCTION public.add_prompt(
    p_user_id   UUID,
    p_raw_text  TEXT
)
RETURNS UUID
LANGUAGE plpgsql
AS $$
DECLARE
    v_prompt_id UUID;
BEGIN
    INSERT INTO public.prompts (user_id, raw_text)
    VALUES (p_user_id, p_raw_text)
    RETURNING prompt_id INTO v_prompt_id;

    /* For demonstration, we simply copy raw text into a "clean" version.
       Replace this with a call to your AI engine or rule‑based cleaner.   */
    INSERT INTO public.prompt_versions (prompt_id, version_type, refined_text)
    VALUES (v_prompt_id, 'clean', p_raw_text);

    RETURN v_prompt_id;
END;
$$;

/* 7. TRIGGER – ensure prompt_versions always contain a "clean" baseline */
CREATE OR REPLACE FUNCTION public.ensure_clean_version()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM public.prompt_versions pv
        WHERE pv.prompt_id = NEW.prompt_id
          AND pv.version_type = 'clean'
    ) THEN
        INSERT INTO public.prompt_versions (prompt_id, version_type, refined_text)
        VALUES (NEW.prompt_id, 'clean', NEW.raw_text);
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_prompt_clean
AFTER INSERT ON public.prompts
FOR EACH ROW
EXECUTE FUNCTION public.ensure_clean_version();

-- ============================================================
-- END OF SCHEMA
-- ============================================================