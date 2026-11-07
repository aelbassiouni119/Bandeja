// Row shapes as they come back from Supabase (see supabase/migrations/0001_init.sql).

export type Coach = {
  id: string; user_id: string | null; email: string; name: string; photo_path: string | null; timezone: string;
  slot_len: number; priority_hours: number; off_day_min: number; cutoff_days: number;
  max_day: number; max_week: number; wa_template: string; bands: number[]; band_step: number; last_court_id: string | null;
  test_balls?: number;   // balls fed per block in the level test (0022); 10 before that
};
export type Notif = { slots: boolean; reminders: boolean; reviews: boolean; invites: boolean };
export type Player = {
  id: string; coach_id: string; user_id: string | null; name: string; own_name: string | null; email: string; phone: string | null;
  photo_path: string | null; level: number; since: string; allow_invites: boolean; notif: Notif;
  provider_id?: string | null;                  // the provider the player trains at (0019); null = any of the coach's
  added_by_desk?: boolean;                      // the desk handed them to this coach (0025)
};
export type Customer = { id: string; provider_id: string; name: string; email: string; phone: string | null; coach_id: string | null; player_id: string | null; created_at: string };
export type Card = { id: string; coach_id: string; name: string; photo_path: string | null; allow_invites: boolean };
export type LevelPoint = { id: string; player_id: string; day: string; level: number };
export type Group = { id: string; coach_id: string; name: string };
export type Member = { group_id: string; player_id: string };
export type Skill = { id: string; coach_id: string; position: number; name: string; weight: number; descriptions: string[] };
export type OptKind = 'well' | 'focus' | 'flag';
export type Option = { id: string; coach_id: string; kind: OptKind; label: string; tip: string | null; position: number };
export type Release = { id: string; coach_id: string; released_at: string; priority_until: string; posted: boolean };
export type PartyStatus = 'pending' | 'joined' | 'declined';
export type Slot = {
  id: string; coach_id: string; day: string; start_time: string; duration: number; kind: 'private' | 'group';
  group_id: string | null; status: 'draft' | 'open' | 'booked'; booked_by: string | null; guests: string[];
  release_id: string | null; request_id: string | null; court_id: string | null;
};
export type SlotParty = { slot_id: string; player_id: string; status: PartyStatus };
export type Request = {
  id: string; coach_id: string; player_id: string; day: string; start_time: string; kind: 'private' | 'group';
  guests: string[]; status: 'open' | 'accepted' | 'declined' | 'cancelled'; created_at: string;
  slot_id: string | null;                       // the offered slot this request is for; null for an off-day request
  seats: number;                                // group: how many players in total (2 or 3)
  court_id?: string | null;                     // the court the player asked for (0019)
  place_id?: string | null;                     // the place the player asked for (0023)
  duration: number;                             // minutes the player asked for (0024)
  decline_reason: 'filled' | 'coach' | null;
};
export type NotifKind = 'confirmed' | 'filled' | 'invite' | 'invite_answer' | 'cancelled' | 'group_joined' | 'group_confirmed' | 'declined' | 'moved'
  | 'tourney_invite' | 'tourney_answer' | 'tourney_dropped' | 'tourney_matches' | 'tourney_score' | 'tourney_result';
export type Move = { id: string; slot_id: string; coach_id: string; to_day: string; to_time: string; to_court_id: string | null; status: 'open' | 'accepted' | 'declined' | 'cancelled'; note: string | null; created_at: string; answered_at: string | null };
export type Notification = {
  id: string; player_id: string; kind: NotifKind; text: string; ref_kind: 'request' | 'slot' | null; ref_id: string | null;
  read_at: string | null; created_at: string;
};
// ref_kind also takes 'tournament' | 'entry' | 'match' from 0017; the UI only reads it for slots and requests
export type RequestParty = { request_id: string; player_id: string; status: PartyStatus };
export type Mood = 'great' | 'good' | 'tough';
export type Review = {
  id: string; coach_id: string; player_id: string; slot_id: string | null; group_id: string | null; day: string;
  duration: number; mood: Mood; ratings: Record<string, number>; went_well: string[]; work_on: string[]; created_at: string;
};
export type ReviewPrivate = { review_id: string; flags: string[] };
export type Assessment = {
  id: string; player_id: string; day: string; scores: Record<string, number>; weights: Record<string, number>;
  fed: Record<string, number>; pressure: Record<string, number>; fed_quality?: Record<string, number>; pressure_quality?: Record<string, number>; balls?: number;
  total: number; max_total: number; level: number; weak: string | null; created_at: string;
};
export type Ask = { id: string; player_id: string; text: string; status: 'open' | 'planned'; created_at: string };
// an unfinished level test, one per player; coach only
export type TestDraft = { coach_id: string; player_id: string; scores: Record<string, number>; fed: Record<string, number>; pressure: Record<string, number>; fed_quality?: Record<string, number>; pressure_quality?: Record<string, number>; balls?: number; updated_at: string };

export type View = 'coach' | 'player' | 'desk';
export type Provider = { id: string; name: string; country?: string; city?: string | null };
export type Place = { id: string; provider_id: string; name: string; timezone: string; open_time: string; close_time: string; position: number; address?: string | null };
export type VenueAdmin = { id: string; email: string; user_id: string | null; provider_id: string; place_id: string | null };
export type ProviderCoach = { provider_id: string; coach_id: string; status: 'invited' | 'active' };
export type Court = { id: string; name: string; place_id: string; position: number };
export type Busy = { court_id: string; day: string; start_time: string; duration: number; kind: 'session' | 'rental' };
export type Rental = { id: string; court_id: string; day: string; start_time: string; duration: number; name: string; phone: string | null; paid: boolean; note: string | null; created_at: string };

export type Data = {
  role: 'coach' | 'player';
  views: View[];             // sides this login can switch between (coach/admin, player of the same coach, desk)
  coach: Coach;
  me: Player | null;          // the signed-in player (player role only)
  players: Player[];          // coach: all players; player: just themselves
  cards: Card[];              // names + photos the user may see
  providers: Provider[];      // providers I may see (coach: mine incl. invitations; player: my coach's)
  places: Place[];            // their places, ordered by position then name
  links: ProviderCoach[];     // coach: my provider links (status invited = pending invitation); player: []
  courts: Court[];
  moves: Move[];             // coach: open move proposals from the desk
  busy: Busy[];              // taken times per court, no names (court_busy_times view)
  history: LevelPoint[];
  groups: Group[];
  members: Member[];
  skills: Skill[];
  options: Option[];
  workDays: string[];
  releases: Release[];
  slots: Slot[];
  slotParty: SlotParty[];
  requests: Request[];
  reqParty: RequestParty[];
  reviews: Review[];
  reviewPrivate: ReviewPrivate[];
  assessments: Assessment[];
  asks: Ask[];
  drafts: TestDraft[];          // coach: unfinished level tests; player: empty
  dayCounts: Record<string, number>; // open requests per day (all players, counts only)
  notifications: Notification[];     // player: own, newest first. coach: empty
};

// What the desk (venue admin) sees: every coach, every customer, every session. Never reviews or notes.
export type DeskData = {
  role: 'desk';
  views: View[];
  me: { name: string; email: string };
  admin: { provider_id: string; place_id: string | null };   // my admin row: tied to one place or the whole provider
  admins: VenueAdmin[];       // every desk login of the provider (readable by all its desks)
  providers: Provider[];
  places: Place[];            // the places I administer
  pending: { coach_id: string; name: string; created_at: string }[];   // coaches invited to the provider, not yet accepted
  coaches: Coach[];
  players: Player[];
  customers: Customer[];      // people the desk added, handed to a coach or not yet
  courts: Court[];
  slots: Slot[];
  slotParty: SlotParty[];
  rentals: Rental[];
  moves: Move[];
  blocks: { court_id: string; day: string; start_time: string; duration: number }[];   // tournament matches on the courts
};

// ---------- tournaments (0017) ----------
export type Competitor = { id: string; user_id: string; tag: string; name: string; country: string; city: string | null; rating: number; matches_played: number; created_at: string };
export type CompetitorCard = { id: string; tag: string; name: string; country: string; city: string | null; rating: number; matches_played: number };
export type TournamentStatus = 'draft' | 'open' | 'closed' | 'generated' | 'finished';
export type Tournament = {
  id: string; provider_id: string; place_id: string; name: string; days: string[]; day_start: string; day_end: string; court_ids: string[];
  match_minutes: number; sets_best_of: 1 | 3; games_per_set: number; tiebreak: boolean; registration_until: string; status: TournamentStatus; created_at: string;
};
export type Division = { id: string; tournament_id: string; name: string; position: number; min_rating: number; max_rating: number; max_pairs: number };
export type EntryStatus = 'pending' | 'accepted' | 'declined' | 'expired' | 'withdrawn' | 'dropped';
export type Entry = { id: string; division_id: string; p1: string; p2: string; status: EntryStatus; hold_until: string; created_at: string; answered_at: string | null };
export type MatchStatus = 'scheduled' | 'reported' | 'confirmed' | 'walkover' | 'void';
export type Match = {
  id: string; tournament_id: string; division_id: string; round: number; entry_a: string; entry_b: string; court_id: string; day: string; start_time: string; duration: number;
  status: MatchStatus; score: number[][] | null; winner: string | null; reported_by: string | null; confirmed_by: string | null; note: string | null;
};
// ---------- tournaments part 2 (0018) ----------
export type RatingEvent = { id: string; competitor_id: string; tournament_id: string | null; match_id: string | null; before: number; after: number; delta: number; seq: number; created_at: string };
export type Delta = { competitor_id: string; delta: number; after: number };
export type RankRow = { rank: number; id: string; tag: string; name: string; city: string | null; rating: number; matches_played: number };
