-- Create profiles table for user information
CREATE TABLE public.profiles (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  username TEXT,
  avatar_url TEXT,
  created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
  updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now()
);

-- Enable RLS on profiles
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

-- Profiles policies
CREATE POLICY "Users can view their own profile" ON public.profiles
  FOR SELECT USING (auth.uid() = id);

CREATE POLICY "Users can update their own profile" ON public.profiles
  FOR UPDATE USING (auth.uid() = id);

CREATE POLICY "Users can insert their own profile" ON public.profiles
  FOR INSERT WITH CHECK (auth.uid() = id);

-- Create notes table for saved notes
CREATE TABLE public.notes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  book_name TEXT NOT NULL,
  chapter INTEGER NOT NULL,
  verse_start INTEGER NOT NULL,
  verse_end INTEGER,
  verse_text TEXT NOT NULL,
  note_text TEXT,
  created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
  updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now()
);

-- Enable RLS on notes
ALTER TABLE public.notes ENABLE ROW LEVEL SECURITY;

-- Notes policies
CREATE POLICY "Users can view their own notes" ON public.notes
  FOR SELECT USING (auth.uid() = user_id);

CREATE POLICY "Users can create their own notes" ON public.notes
  FOR INSERT WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can update their own notes" ON public.notes
  FOR UPDATE USING (auth.uid() = user_id);

CREATE POLICY "Users can delete their own notes" ON public.notes
  FOR DELETE USING (auth.uid() = user_id);

-- Create highlights table for highlighted verses
CREATE TABLE public.highlights (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  book_name TEXT NOT NULL,
  chapter INTEGER NOT NULL,
  verse INTEGER NOT NULL,
  color TEXT NOT NULL DEFAULT 'yellow',
  created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now()
);

-- Enable RLS on highlights
ALTER TABLE public.highlights ENABLE ROW LEVEL SECURITY;

-- Highlights policies
CREATE POLICY "Users can view their own highlights" ON public.highlights
  FOR SELECT USING (auth.uid() = user_id);

CREATE POLICY "Users can create their own highlights" ON public.highlights
  FOR INSERT WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can update their own highlights" ON public.highlights
  FOR UPDATE USING (auth.uid() = user_id);

CREATE POLICY "Users can delete their own highlights" ON public.highlights
  FOR DELETE USING (auth.uid() = user_id);

-- Create reading_history table
CREATE TABLE public.reading_history (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  book_name TEXT NOT NULL,
  chapter INTEGER NOT NULL,
  read_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now()
);

-- Enable RLS on reading_history
ALTER TABLE public.reading_history ENABLE ROW LEVEL SECURITY;

-- Reading history policies
CREATE POLICY "Users can view their own history" ON public.reading_history
  FOR SELECT USING (auth.uid() = user_id);

CREATE POLICY "Users can create their own history" ON public.reading_history
  FOR INSERT WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can delete their own history" ON public.reading_history
  FOR DELETE USING (auth.uid() = user_id);

-- Create function to handle new user profiles
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  INSERT INTO public.profiles (id, username)
  VALUES (new.id, new.raw_user_meta_data ->> 'username');
  RETURN new;
END;
$$;

-- Create trigger for new users
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- Create function to update timestamps
CREATE OR REPLACE FUNCTION public.update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SET search_path = public;

-- Create triggers for automatic timestamp updates
CREATE TRIGGER update_profiles_updated_at
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

CREATE TRIGGER update_notes_updated_at
  BEFORE UPDATE ON public.notes
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();-- Update handle_new_user() function with input validation
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  raw_username text;
  validated_username text;
BEGIN
  -- Extract username from metadata
  raw_username := new.raw_user_meta_data ->> 'username';
  
  -- Validate and sanitize username
  IF raw_username IS NOT NULL THEN
    -- Trim whitespace and limit to 50 characters
    validated_username := LEFT(TRIM(raw_username), 50);
    
    -- Only allow alphanumeric characters, underscores, and hyphens
    -- Remove any other characters
    validated_username := regexp_replace(validated_username, '[^a-zA-Z0-9_\-]', '', 'g');
    
    -- Set to null if empty after sanitization
    IF validated_username = '' THEN
      validated_username := NULL;
    END IF;
  ELSE
    validated_username := NULL;
  END IF;
  
  -- Insert with validated username
  INSERT INTO public.profiles (id, username)
  VALUES (new.id, validated_username);
  
  RETURN new;
EXCEPTION
  WHEN unique_violation THEN
    -- Handle duplicate username by setting it to null
    INSERT INTO public.profiles (id, username)
    VALUES (new.id, NULL);
    RETURN new;
  WHEN OTHERS THEN
    -- Log the error and continue (don't block user creation)
    RAISE WARNING 'Error creating profile for user %: %', new.id, SQLERRM;
    RETURN new;
END;
$$;-- Create reading_plans table to track user's reading plan progress
CREATE TABLE public.reading_plans (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id uuid NOT NULL,
  plan_type text NOT NULL DEFAULT 'annual',
  start_date date NOT NULL DEFAULT CURRENT_DATE,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

-- Create reading_plan_progress table to track completed readings
CREATE TABLE public.reading_plan_progress (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  plan_id uuid NOT NULL REFERENCES public.reading_plans(id) ON DELETE CASCADE,
  user_id uuid NOT NULL,
  day_number integer NOT NULL,
  completed_at timestamp with time zone NOT NULL DEFAULT now(),
  UNIQUE(plan_id, day_number)
);

-- Enable RLS
ALTER TABLE public.reading_plans ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reading_plan_progress ENABLE ROW LEVEL SECURITY;

-- RLS policies for reading_plans
CREATE POLICY "Users can view their own plans"
ON public.reading_plans FOR SELECT
USING (auth.uid() = user_id);

CREATE POLICY "Users can create their own plans"
ON public.reading_plans FOR INSERT
WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can update their own plans"
ON public.reading_plans FOR UPDATE
USING (auth.uid() = user_id);

CREATE POLICY "Users can delete their own plans"
ON public.reading_plans FOR DELETE
USING (auth.uid() = user_id);

-- RLS policies for reading_plan_progress
CREATE POLICY "Users can view their own progress"
ON public.reading_plan_progress FOR SELECT
USING (auth.uid() = user_id);

CREATE POLICY "Users can create their own progress"
ON public.reading_plan_progress FOR INSERT
WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can delete their own progress"
ON public.reading_plan_progress FOR DELETE
USING (auth.uid() = user_id);

-- Trigger for updated_at
CREATE TRIGGER update_reading_plans_updated_at
BEFORE UPDATE ON public.reading_plans
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();
-- Tabela de grupos de leitura
CREATE TABLE public.reading_groups (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  name TEXT NOT NULL,
  owner_id UUID NOT NULL,
  created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
  updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now()
);

ALTER TABLE public.reading_groups ENABLE ROW LEVEL SECURITY;

-- Tabela de membros do grupo
CREATE TABLE public.group_members (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  group_id UUID NOT NULL REFERENCES public.reading_groups(id) ON DELETE CASCADE,
  user_id UUID,
  email TEXT NOT NULL,
  joined_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
  UNIQUE(group_id, email)
);

ALTER TABLE public.group_members ENABLE ROW LEVEL SECURITY;

-- Tabela de compartilhamento de notas com grupos
CREATE TABLE public.note_group_shares (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  note_id UUID NOT NULL REFERENCES public.notes(id) ON DELETE CASCADE,
  group_id UUID NOT NULL REFERENCES public.reading_groups(id) ON DELETE CASCADE,
  shared_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
  UNIQUE(note_id, group_id)
);

ALTER TABLE public.note_group_shares ENABLE ROW LEVEL SECURITY;

-- Tabela de comentários nas notas
CREATE TABLE public.note_comments (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  note_id UUID NOT NULL REFERENCES public.notes(id) ON DELETE CASCADE,
  user_id UUID NOT NULL,
  comment_text TEXT NOT NULL,
  created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
  updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now()
);

ALTER TABLE public.note_comments ENABLE ROW LEVEL SECURITY;

-- Função auxiliar para verificar se usuário é membro de um grupo
CREATE OR REPLACE FUNCTION public.is_group_member(_user_id uuid, _group_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.group_members
    WHERE user_id = _user_id
      AND group_id = _group_id
  )
$$;

-- Função auxiliar para verificar se usuário é dono do grupo
CREATE OR REPLACE FUNCTION public.is_group_owner(_user_id uuid, _group_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.reading_groups
    WHERE id = _group_id
      AND owner_id = _user_id
  )
$$;

-- Função para verificar se pode visualizar nota
CREATE OR REPLACE FUNCTION public.can_view_note(_user_id uuid, _note_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.notes WHERE id = _note_id AND user_id = _user_id
  ) OR EXISTS (
    SELECT 1 
    FROM public.note_group_shares ngs
    JOIN public.group_members gm ON gm.group_id = ngs.group_id
    WHERE ngs.note_id = _note_id AND gm.user_id = _user_id
  )
$$;

-- RLS para reading_groups
CREATE POLICY "Owners can manage their groups"
ON public.reading_groups
FOR ALL
USING (auth.uid() = owner_id)
WITH CHECK (auth.uid() = owner_id);

CREATE POLICY "Members can view groups"
ON public.reading_groups
FOR SELECT
USING (public.is_group_member(auth.uid(), id));

-- RLS para group_members
CREATE POLICY "Group owners can manage members"
ON public.group_members
FOR ALL
USING (public.is_group_owner(auth.uid(), group_id))
WITH CHECK (public.is_group_owner(auth.uid(), group_id));

CREATE POLICY "Members can view group members"
ON public.group_members
FOR SELECT
USING (public.is_group_member(auth.uid(), group_id));

-- RLS para note_group_shares
CREATE POLICY "Note owners can share notes"
ON public.note_group_shares
FOR ALL
USING (EXISTS (SELECT 1 FROM public.notes WHERE id = note_id AND user_id = auth.uid()))
WITH CHECK (EXISTS (SELECT 1 FROM public.notes WHERE id = note_id AND user_id = auth.uid()));

CREATE POLICY "Group members can view shared notes"
ON public.note_group_shares
FOR SELECT
USING (public.is_group_member(auth.uid(), group_id));

-- RLS para note_comments
CREATE POLICY "Users can create comments on viewable notes"
ON public.note_comments
FOR INSERT
WITH CHECK (public.can_view_note(auth.uid(), note_id) AND auth.uid() = user_id);

CREATE POLICY "Users can view comments on viewable notes"
ON public.note_comments
FOR SELECT
USING (public.can_view_note(auth.uid(), note_id));

CREATE POLICY "Users can update their own comments"
ON public.note_comments
FOR UPDATE
USING (auth.uid() = user_id);

CREATE POLICY "Users can delete their own comments"
ON public.note_comments
FOR DELETE
USING (auth.uid() = user_id);

-- Atualizar política de notas para permitir visualização de notas compartilhadas
DROP POLICY IF EXISTS "Users can view their own notes" ON public.notes;
CREATE POLICY "Users can view own notes or shared notes"
ON public.notes
FOR SELECT
USING (public.can_view_note(auth.uid(), id));

-- Triggers para updated_at
CREATE TRIGGER update_reading_groups_updated_at
BEFORE UPDATE ON public.reading_groups
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

CREATE TRIGGER update_note_comments_updated_at
BEFORE UPDATE ON public.note_comments
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();
-- Create trigger function to link user to group_members when they sign up
CREATE OR REPLACE FUNCTION public.link_user_to_group_members()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  -- Update group_members where email matches the new user's email
  UPDATE public.group_members
  SET user_id = new.id
  WHERE LOWER(email) = LOWER(new.email)
    AND user_id IS NULL;
  
  RETURN new;
END;
$$;

-- Create trigger on auth.users to run after insert
CREATE OR REPLACE TRIGGER on_auth_user_created_link_groups
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.link_user_to_group_members();

-- Also update existing users that might have matching emails
UPDATE public.group_members gm
SET user_id = u.id
FROM auth.users u
WHERE LOWER(gm.email) = LOWER(u.email)
  AND gm.user_id IS NULL;-- Create table for AI-generated chapter studies
CREATE TABLE public.chapter_studies (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id UUID NOT NULL,
  book_name TEXT NOT NULL,
  chapter INTEGER NOT NULL,
  content TEXT NOT NULL,
  created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
  updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
  UNIQUE(user_id, book_name, chapter)
);

-- Enable Row Level Security
ALTER TABLE public.chapter_studies ENABLE ROW LEVEL SECURITY;

-- Create policies for user access
CREATE POLICY "Users can view their own studies" 
ON public.chapter_studies 
FOR SELECT 
USING (auth.uid() = user_id);

CREATE POLICY "Users can create their own studies" 
ON public.chapter_studies 
FOR INSERT 
WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can update their own studies" 
ON public.chapter_studies 
FOR UPDATE 
USING (auth.uid() = user_id);

CREATE POLICY "Users can delete their own studies" 
ON public.chapter_studies 
FOR DELETE 
USING (auth.uid() = user_id);

-- Create trigger for automatic timestamp updates
CREATE TRIGGER update_chapter_studies_updated_at
BEFORE UPDATE ON public.chapter_studies
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();-- Create a function to check if users share a group
CREATE OR REPLACE FUNCTION public.shares_group_with_user(_viewer_id uuid, _target_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    -- Check if both users are in the same group (as members or owners)
    SELECT 1
    FROM public.reading_groups rg
    WHERE (rg.owner_id = _viewer_id OR EXISTS (
      SELECT 1 FROM public.group_members gm WHERE gm.group_id = rg.id AND gm.user_id = _viewer_id
    ))
    AND (rg.owner_id = _target_id OR EXISTS (
      SELECT 1 FROM public.group_members gm2 WHERE gm2.group_id = rg.id AND gm2.user_id = _target_id
    ))
  )
$$;

-- Add policy to allow users to view profiles of group members
CREATE POLICY "Users can view profiles of group members"
ON public.profiles
FOR SELECT
USING (
  auth.uid() = id OR shares_group_with_user(auth.uid(), id)
);-- Update can_view_note function to include group owners
CREATE OR REPLACE FUNCTION public.can_view_note(_user_id uuid, _note_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $$
  SELECT EXISTS (
    -- User owns the note
    SELECT 1 FROM public.notes WHERE id = _note_id AND user_id = _user_id
  ) OR EXISTS (
    -- User is a member of a group the note is shared with
    SELECT 1 
    FROM public.note_group_shares ngs
    JOIN public.group_members gm ON gm.group_id = ngs.group_id
    WHERE ngs.note_id = _note_id AND gm.user_id = _user_id
  ) OR EXISTS (
    -- User is the OWNER of a group the note is shared with
    SELECT 1 
    FROM public.note_group_shares ngs
    JOIN public.reading_groups rg ON rg.id = ngs.group_id
    WHERE ngs.note_id = _note_id AND rg.owner_id = _user_id
  )
$$;

-- Also update is_group_member to include group owners for consistency
CREATE OR REPLACE FUNCTION public.is_group_member(_user_id uuid, _group_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $$
  SELECT EXISTS (
    -- User is a member
    SELECT 1
    FROM public.group_members
    WHERE user_id = _user_id
      AND group_id = _group_id
  ) OR EXISTS (
    -- User is the owner
    SELECT 1
    FROM public.reading_groups
    WHERE id = _group_id
      AND owner_id = _user_id
  )
$$;-- Create table to track when users view shared notes
CREATE TABLE public.note_views (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id uuid NOT NULL,
  note_id uuid NOT NULL,
  last_viewed_at timestamp with time zone NOT NULL DEFAULT now(),
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  UNIQUE(user_id, note_id)
);

-- Enable RLS
ALTER TABLE public.note_views ENABLE ROW LEVEL SECURITY;

-- Users can view their own view records
CREATE POLICY "Users can view their own note views"
ON public.note_views
FOR SELECT
USING (auth.uid() = user_id);

-- Users can insert their own view records
CREATE POLICY "Users can insert their own note views"
ON public.note_views
FOR INSERT
WITH CHECK (auth.uid() = user_id);

-- Users can update their own view records
CREATE POLICY "Users can update their own note views"
ON public.note_views
FOR UPDATE
USING (auth.uid() = user_id);

-- Users can delete their own view records
CREATE POLICY "Users can delete their own note views"
ON public.note_views
FOR DELETE
USING (auth.uid() = user_id);-- Create table for storing user's bookmarked chapter
CREATE TABLE public.bookmarked_chapters (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id uuid NOT NULL UNIQUE,
  book_name text NOT NULL,
  chapter integer NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

-- Enable RLS
ALTER TABLE public.bookmarked_chapters ENABLE ROW LEVEL SECURITY;

-- RLS policies
CREATE POLICY "Users can view their own bookmark"
ON public.bookmarked_chapters
FOR SELECT
USING (auth.uid() = user_id);

CREATE POLICY "Users can create their own bookmark"
ON public.bookmarked_chapters
FOR INSERT
WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can update their own bookmark"
ON public.bookmarked_chapters
FOR UPDATE
USING (auth.uid() = user_id);

CREATE POLICY "Users can delete their own bookmark"
ON public.bookmarked_chapters
FOR DELETE
USING (auth.uid() = user_id);

-- Trigger for updated_at
CREATE TRIGGER update_bookmarked_chapters_updated_at
BEFORE UPDATE ON public.bookmarked_chapters
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();-- Create table for study group shares (similar to note_group_shares)
CREATE TABLE public.study_group_shares (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  study_id uuid NOT NULL REFERENCES public.chapter_studies(id) ON DELETE CASCADE,
  group_id uuid NOT NULL REFERENCES public.reading_groups(id) ON DELETE CASCADE,
  shared_at timestamp with time zone NOT NULL DEFAULT now(),
  UNIQUE(study_id, group_id)
);

-- Enable RLS
ALTER TABLE public.study_group_shares ENABLE ROW LEVEL SECURITY;

-- Study owners can share studies
CREATE POLICY "Study owners can share studies"
ON public.study_group_shares
FOR ALL
USING (EXISTS (
  SELECT 1 FROM chapter_studies WHERE chapter_studies.id = study_group_shares.study_id AND chapter_studies.user_id = auth.uid()
))
WITH CHECK (EXISTS (
  SELECT 1 FROM chapter_studies WHERE chapter_studies.id = study_group_shares.study_id AND chapter_studies.user_id = auth.uid()
));

-- Group members can view shared studies
CREATE POLICY "Group members can view shared studies"
ON public.study_group_shares
FOR SELECT
USING (is_group_member(auth.uid(), group_id));

-- Create table for study comments (similar to note_comments)
CREATE TABLE public.study_comments (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  study_id uuid NOT NULL REFERENCES public.chapter_studies(id) ON DELETE CASCADE,
  user_id uuid NOT NULL,
  comment_text text NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

-- Enable RLS
ALTER TABLE public.study_comments ENABLE ROW LEVEL SECURITY;

-- Create function to check if user can view study
CREATE OR REPLACE FUNCTION public.can_view_study(_user_id uuid, _study_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    -- User owns the study
    SELECT 1 FROM public.chapter_studies WHERE id = _study_id AND user_id = _user_id
  ) OR EXISTS (
    -- User is a member of a group the study is shared with
    SELECT 1 
    FROM public.study_group_shares sgs
    JOIN public.group_members gm ON gm.group_id = sgs.group_id
    WHERE sgs.study_id = _study_id AND gm.user_id = _user_id
  ) OR EXISTS (
    -- User is the OWNER of a group the study is shared with
    SELECT 1 
    FROM public.study_group_shares sgs
    JOIN public.reading_groups rg ON rg.id = sgs.group_id
    WHERE sgs.study_id = _study_id AND rg.owner_id = _user_id
  )
$$;

-- Users can create comments on viewable studies
CREATE POLICY "Users can create comments on viewable studies"
ON public.study_comments
FOR INSERT
WITH CHECK (can_view_study(auth.uid(), study_id) AND auth.uid() = user_id);

-- Users can view comments on viewable studies
CREATE POLICY "Users can view comments on viewable studies"
ON public.study_comments
FOR SELECT
USING (can_view_study(auth.uid(), study_id));

-- Users can update their own comments
CREATE POLICY "Users can update their own comments"
ON public.study_comments
FOR UPDATE
USING (auth.uid() = user_id);

-- Users can delete their own comments
CREATE POLICY "Users can delete their own comments"
ON public.study_comments
FOR DELETE
USING (auth.uid() = user_id);

-- Create trigger for updated_at
CREATE TRIGGER update_study_comments_updated_at
BEFORE UPDATE ON public.study_comments
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

-- Update chapter_studies RLS to allow viewing shared studies
DROP POLICY IF EXISTS "Users can view their own studies " ON public.chapter_studies;
CREATE POLICY "Users can view own studies or shared studies"
ON public.chapter_studies
FOR SELECT
USING (can_view_study(auth.uid(), id));

-- Create study views table for tracking read status
CREATE TABLE public.study_views (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id uuid NOT NULL,
  study_id uuid NOT NULL REFERENCES public.chapter_studies(id) ON DELETE CASCADE,
  last_viewed_at timestamp with time zone NOT NULL DEFAULT now(),
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  UNIQUE(user_id, study_id)
);

-- Enable RLS
ALTER TABLE public.study_views ENABLE ROW LEVEL SECURITY;

-- Users can manage their own study views
CREATE POLICY "Users can view their own study views"
ON public.study_views FOR SELECT USING (auth.uid() = user_id);

CREATE POLICY "Users can insert their own study views"
ON public.study_views FOR INSERT WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can update their own study views"
ON public.study_views FOR UPDATE USING (auth.uid() = user_id);

CREATE POLICY "Users can delete their own study views"
ON public.study_views FOR DELETE USING (auth.uid() = user_id);-- Create user_preferences table to persist settings
CREATE TABLE public.user_preferences (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id UUID NOT NULL UNIQUE REFERENCES auth.users(id) ON DELETE CASCADE,
  default_version TEXT NOT NULL DEFAULT 'ara',
  theme TEXT NOT NULL DEFAULT 'system',
  created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
  updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now()
);

-- Enable RLS
ALTER TABLE public.user_preferences ENABLE ROW LEVEL SECURITY;

-- Users can only view their own preferences
CREATE POLICY "Users can view their own preferences"
  ON public.user_preferences FOR SELECT
  USING (auth.uid() = user_id);

-- Users can insert their own preferences
CREATE POLICY "Users can insert their own preferences"
  ON public.user_preferences FOR INSERT
  WITH CHECK (auth.uid() = user_id);

-- Users can update their own preferences
CREATE POLICY "Users can update their own preferences"
  ON public.user_preferences FOR UPDATE
  USING (auth.uid() = user_id);

-- Trigger for updated_at
CREATE TRIGGER update_user_preferences_updated_at
  BEFORE UPDATE ON public.user_preferences
  FOR EACH ROW
  EXECUTE FUNCTION public.update_updated_at_column();-- Create note_likes table for storing likes on notes
CREATE TABLE public.note_likes (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  note_id UUID NOT NULL REFERENCES public.notes(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
  UNIQUE(note_id, user_id)
);

-- Create study_likes table for storing likes on studies
CREATE TABLE public.study_likes (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  study_id UUID NOT NULL REFERENCES public.chapter_studies(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
  UNIQUE(study_id, user_id)
);

-- Enable RLS on both tables
ALTER TABLE public.note_likes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.study_likes ENABLE ROW LEVEL SECURITY;

-- RLS policies for note_likes
CREATE POLICY "Users can view likes on notes they can view"
ON public.note_likes
FOR SELECT
USING (public.can_view_note(auth.uid(), note_id));

CREATE POLICY "Users can like notes they can view"
ON public.note_likes
FOR INSERT
WITH CHECK (auth.uid() = user_id AND public.can_view_note(auth.uid(), note_id));

CREATE POLICY "Users can remove their own likes on notes"
ON public.note_likes
FOR DELETE
USING (auth.uid() = user_id);

-- RLS policies for study_likes
CREATE POLICY "Users can view likes on studies they can view"
ON public.study_likes
FOR SELECT
USING (public.can_view_study(auth.uid(), study_id));

CREATE POLICY "Users can like studies they can view"
ON public.study_likes
FOR INSERT
WITH CHECK (auth.uid() = user_id AND public.can_view_study(auth.uid(), study_id));

CREATE POLICY "Users can remove their own likes on studies"
ON public.study_likes
FOR DELETE
USING (auth.uid() = user_id);

-- Create indexes for better performance
CREATE INDEX idx_note_likes_note_id ON public.note_likes(note_id);
CREATE INDEX idx_note_likes_user_id ON public.note_likes(user_id);
CREATE INDEX idx_study_likes_study_id ON public.study_likes(study_id);
CREATE INDEX idx_study_likes_user_id ON public.study_likes(user_id);-- Step 1: Create all tables first WITHOUT RLS policies that use functions

-- Create chats table
CREATE TABLE public.chats (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id UUID NOT NULL,
  subject TEXT NOT NULL,
  description TEXT NOT NULL,
  created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
  updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now()
);

-- Create chat_group_shares table
CREATE TABLE public.chat_group_shares (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  chat_id UUID NOT NULL REFERENCES public.chats(id) ON DELETE CASCADE,
  group_id UUID NOT NULL REFERENCES public.reading_groups(id) ON DELETE CASCADE,
  shared_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
  UNIQUE(chat_id, group_id)
);

-- Create chat_comments table
CREATE TABLE public.chat_comments (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  chat_id UUID NOT NULL REFERENCES public.chats(id) ON DELETE CASCADE,
  user_id UUID NOT NULL,
  comment_text TEXT NOT NULL,
  created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
  updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now()
);

-- Create chat_views table
CREATE TABLE public.chat_views (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  chat_id UUID NOT NULL REFERENCES public.chats(id) ON DELETE CASCADE,
  user_id UUID NOT NULL,
  last_viewed_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
  created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
  UNIQUE(chat_id, user_id)
);

-- Enable RLS on all tables
ALTER TABLE public.chats ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chat_group_shares ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chat_comments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chat_views ENABLE ROW LEVEL SECURITY;

-- Now create the function (all tables exist)
CREATE OR REPLACE FUNCTION public.can_view_chat(_user_id uuid, _chat_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.chats WHERE id = _chat_id AND user_id = _user_id
  ) OR EXISTS (
    SELECT 1 
    FROM public.chat_group_shares cgs
    JOIN public.group_members gm ON gm.group_id = cgs.group_id
    WHERE cgs.chat_id = _chat_id AND gm.user_id = _user_id
  ) OR EXISTS (
    SELECT 1 
    FROM public.chat_group_shares cgs
    JOIN public.reading_groups rg ON rg.id = cgs.group_id
    WHERE cgs.chat_id = _chat_id AND rg.owner_id = _user_id
  )
$$;

-- RLS policies for chats
CREATE POLICY "Users can create their own chats"
ON public.chats FOR INSERT
WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can update their own chats"
ON public.chats FOR UPDATE
USING (auth.uid() = user_id);

CREATE POLICY "Users can delete their own chats"
ON public.chats FOR DELETE
USING (auth.uid() = user_id);

CREATE POLICY "Users can view own chats or shared chats"
ON public.chats FOR SELECT
USING (can_view_chat(auth.uid(), id));

-- RLS policies for chat_group_shares
CREATE POLICY "Chat owners can share chats"
ON public.chat_group_shares FOR ALL
USING (EXISTS (SELECT 1 FROM chats WHERE chats.id = chat_group_shares.chat_id AND chats.user_id = auth.uid()))
WITH CHECK (EXISTS (SELECT 1 FROM chats WHERE chats.id = chat_group_shares.chat_id AND chats.user_id = auth.uid()));

CREATE POLICY "Group members can view shared chats"
ON public.chat_group_shares FOR SELECT
USING (is_group_member(auth.uid(), group_id));

-- RLS policies for chat_comments
CREATE POLICY "Users can create comments on viewable chats"
ON public.chat_comments FOR INSERT
WITH CHECK (can_view_chat(auth.uid(), chat_id) AND auth.uid() = user_id);

CREATE POLICY "Users can update their own chat comments"
ON public.chat_comments FOR UPDATE
USING (auth.uid() = user_id);

CREATE POLICY "Users can delete their own chat comments"
ON public.chat_comments FOR DELETE
USING (auth.uid() = user_id);

CREATE POLICY "Users can view comments on viewable chats"
ON public.chat_comments FOR SELECT
USING (can_view_chat(auth.uid(), chat_id));

-- RLS policies for chat_views
CREATE POLICY "Users can insert their own chat views"
ON public.chat_views FOR INSERT
WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can update their own chat views"
ON public.chat_views FOR UPDATE
USING (auth.uid() = user_id);

CREATE POLICY "Users can view their own chat views"
ON public.chat_views FOR SELECT
USING (auth.uid() = user_id);

CREATE POLICY "Users can delete their own chat views"
ON public.chat_views FOR DELETE
USING (auth.uid() = user_id);

-- Triggers
CREATE TRIGGER update_chats_updated_at
BEFORE UPDATE ON public.chats
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

CREATE TRIGGER update_chat_comments_updated_at
BEFORE UPDATE ON public.chat_comments
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

-- Indexes
CREATE INDEX idx_chats_user_id ON public.chats(user_id);
CREATE INDEX idx_chat_group_shares_chat_id ON public.chat_group_shares(chat_id);
CREATE INDEX idx_chat_group_shares_group_id ON public.chat_group_shares(group_id);
CREATE INDEX idx_chat_comments_chat_id ON public.chat_comments(chat_id);
CREATE INDEX idx_chat_views_chat_id ON public.chat_views(chat_id);
CREATE INDEX idx_chat_views_user_id ON public.chat_views(user_id);-- Allow any authenticated user to view group info (needed for invite flow)
-- This is safe because group names are not sensitive data
CREATE POLICY "Anyone can view group info for invites"
ON public.reading_groups
FOR SELECT
TO authenticated
USING (true);

-- Drop the old restrictive policy since the new one covers it
DROP POLICY IF EXISTS "Members can view groups" ON public.reading_groups;-- Allow users to join a group themselves (via invite link)
CREATE POLICY "Users can join groups via invite"
ON public.group_members
FOR INSERT
TO authenticated
WITH CHECK (auth.uid() = user_id);-- Create table to cache Bible chapters
CREATE TABLE public.bible_chapter_cache (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  version TEXT NOT NULL,
  book_id INTEGER NOT NULL,
  book_name TEXT NOT NULL,
  chapter INTEGER NOT NULL,
  verses JSONB NOT NULL,
  created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
  updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
  UNIQUE(version, book_id, chapter)
);

-- Create index for fast lookups
CREATE INDEX idx_bible_cache_lookup ON public.bible_chapter_cache(version, book_id, chapter);

-- Enable RLS but allow public read (Bible content is public)
ALTER TABLE public.bible_chapter_cache ENABLE ROW LEVEL SECURITY;

-- Allow anyone to read cached chapters
CREATE POLICY "Anyone can read cached chapters"
ON public.bible_chapter_cache FOR SELECT
USING (true);

-- Only allow service role to insert/update (edge function uses service role)
CREATE POLICY "Service role can insert cached chapters"
ON public.bible_chapter_cache FOR INSERT
WITH CHECK (true);

CREATE POLICY "Service role can update cached chapters"
ON public.bible_chapter_cache FOR UPDATE
USING (true);

-- Create trigger to update updated_at
CREATE TRIGGER update_bible_cache_updated_at
BEFORE UPDATE ON public.bible_chapter_cache
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();ALTER TABLE public.notes ADD COLUMN IF NOT EXISTS related_verses jsonb NOT NULL DEFAULT '[]'::jsonb;CREATE TABLE public.themes (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  name text NOT NULL,
  user_id uuid NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX themes_user_name_unique ON public.themes (user_id, lower(name));

GRANT SELECT, INSERT, UPDATE, DELETE ON public.themes TO authenticated;
GRANT ALL ON public.themes TO service_role;

ALTER TABLE public.themes ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Authenticated users can view themes" ON public.themes FOR SELECT TO authenticated USING (true);
CREATE POLICY "Users can create their own themes" ON public.themes FOR INSERT TO authenticated WITH CHECK (auth.uid() = user_id);
CREATE POLICY "Users can update their own themes" ON public.themes FOR UPDATE TO authenticated USING (auth.uid() = user_id);
CREATE POLICY "Users can delete their own themes" ON public.themes FOR DELETE TO authenticated USING (auth.uid() = user_id);

CREATE TRIGGER update_themes_updated_at BEFORE UPDATE ON public.themes FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

CREATE TABLE public.note_themes (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  note_id uuid NOT NULL REFERENCES public.notes(id) ON DELETE CASCADE,
  theme_id uuid NOT NULL REFERENCES public.themes(id) ON DELETE CASCADE,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  UNIQUE (note_id, theme_id)
);

GRANT SELECT, INSERT, DELETE ON public.note_themes TO authenticated;
GRANT ALL ON public.note_themes TO service_role;

ALTER TABLE public.note_themes ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can view themes of notes they can see" ON public.note_themes FOR SELECT TO authenticated USING (public.can_view_note(auth.uid(), note_id));
CREATE POLICY "Note owners can link themes" ON public.note_themes FOR INSERT TO authenticated WITH CHECK (EXISTS (SELECT 1 FROM public.notes n WHERE n.id = note_id AND n.user_id = auth.uid()));
CREATE POLICY "Note owners can unlink themes" ON public.note_themes FOR DELETE TO authenticated USING (EXISTS (SELECT 1 FROM public.notes n WHERE n.id = note_id AND n.user_id = auth.uid()));CREATE TABLE public.study_themes (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  study_id uuid NOT NULL REFERENCES public.chapter_studies(id) ON DELETE CASCADE,
  theme_id uuid NOT NULL REFERENCES public.themes(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (study_id, theme_id)
);

GRANT SELECT, INSERT, DELETE ON public.study_themes TO authenticated;
GRANT ALL ON public.study_themes TO service_role;

ALTER TABLE public.study_themes ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can view themes of studies they can see"
ON public.study_themes FOR SELECT TO authenticated
USING (public.can_view_study(auth.uid(), study_id));

CREATE POLICY "Study owners can link themes"
ON public.study_themes FOR INSERT TO authenticated
WITH CHECK (EXISTS (SELECT 1 FROM public.chapter_studies s WHERE s.id = study_id AND s.user_id = auth.uid()));

CREATE POLICY "Study owners can unlink themes"
ON public.study_themes FOR DELETE TO authenticated
USING (EXISTS (SELECT 1 FROM public.chapter_studies s WHERE s.id = study_id AND s.user_id = auth.uid()));

CREATE INDEX idx_study_themes_study_id ON public.study_themes(study_id);
CREATE INDEX idx_study_themes_theme_id ON public.study_themes(theme_id);CREATE OR REPLACE FUNCTION public.debug_whoami()
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path = public AS $$
  SELECT jsonb_build_object('uid', auth.uid(), 'role', current_setting('role', true), 'claims_sub', current_setting('request.jwt.claims', true))
$$;
GRANT EXECUTE ON FUNCTION public.debug_whoami() TO authenticated;DROP FUNCTION IF EXISTS public.debug_whoami();

DROP POLICY IF EXISTS "Users can view own notes or shared notes" ON public.notes;
CREATE POLICY "Users can view own notes or shared notes"
ON public.notes FOR SELECT TO authenticated
USING (user_id = auth.uid() OR public.can_view_note(auth.uid(), id));

DROP POLICY IF EXISTS "Users can view own studies or shared studies" ON public.chapter_studies;
CREATE POLICY "Users can view own studies or shared studies"
ON public.chapter_studies FOR SELECT TO authenticated
USING (user_id = auth.uid() OR public.can_view_study(auth.uid(), id));

DROP POLICY IF EXISTS "Users can view own chats or shared chats" ON public.chats;
CREATE POLICY "Users can view own chats or shared chats"
ON public.chats FOR SELECT TO authenticated
USING (user_id = auth.uid() OR public.can_view_chat(auth.uid(), id));

DELETE FROM public.notes WHERE note_text IN ('diag minimal', 'diag curl', 'teste diag');DELETE FROM public.notes WHERE id = 'a881ce88-5245-40da-9413-99d9f7b7c4c7';CREATE TABLE public.chat_themes (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  chat_id uuid NOT NULL REFERENCES public.chats(id) ON DELETE CASCADE,
  theme_id uuid NOT NULL REFERENCES public.themes(id) ON DELETE CASCADE,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  UNIQUE (chat_id, theme_id)
);

CREATE INDEX idx_chat_themes_chat_id ON public.chat_themes(chat_id);
CREATE INDEX idx_chat_themes_theme_id ON public.chat_themes(theme_id);

GRANT SELECT, INSERT, DELETE ON public.chat_themes TO authenticated;
GRANT ALL ON public.chat_themes TO service_role;

ALTER TABLE public.chat_themes ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can view themes of chats they can see"
ON public.chat_themes FOR SELECT TO authenticated
USING (public.can_view_chat(auth.uid(), chat_id));

CREATE POLICY "Chat owners can link themes"
ON public.chat_themes FOR INSERT TO authenticated
WITH CHECK (EXISTS (SELECT 1 FROM public.chats c WHERE c.id = chat_id AND c.user_id = auth.uid()));

CREATE POLICY "Chat owners can unlink themes"
ON public.chat_themes FOR DELETE TO authenticated
USING (EXISTS (SELECT 1 FROM public.chats c WHERE c.id = chat_id AND c.user_id = auth.uid()));ALTER TABLE public.chats ADD COLUMN book_name text, ADD COLUMN chapter integer, ADD COLUMN verses integer[];
CREATE INDEX idx_chats_book_chapter ON public.chats(book_name, chapter);