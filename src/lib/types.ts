export type Format = "5v5" | "7v7" | "9v9" | "11v11" | "other";
export type Surface = "turf" | "grass" | "indoor" | "gravel" | "other";
export type Level = "beginner" | "casual" | "mixed" | "competitive";
export type BookingStatus = "confirmed" | "waitlisted" | "cancelled" | "removed";
export type PaymentStatus = "unpaid" | "paid" | "refunded" | "waived";

export type Profile = {
  id: string;
  display_name: string;
  avatar_url: string | null;
  level: number | null;
  position: string | null;
};

export type Game = {
  id: string;
  code: string;
  organiser_id: string;
  title: string;
  venue: string;
  address: string | null;
  starts_at: string;
  duration_min: number;
  format: Format;
  surface: Surface;
  level: Level;
  capacity: number;
  pitch_cost_sek: number;
  price_sek: number;
  swish_number: string | null;
  free_cancel_hours: number;
  notes: string | null;
  visibility: "public" | "unlisted";
  status: "open" | "cancelled";
  created_at: string;
};

export type Booking = {
  id: string;
  game_id: string;
  user_id: string;
  guest_name: string | null;
  status: BookingStatus;
  payment_status: PaymentStatus;
  owes_late_fee: boolean;
  created_at: string;
  cancelled_at: string | null;
};

export type BookingWithProfile = Booking & { profile: Profile | null };

export type Message = {
  id: number;
  game_id: string;
  user_id: string;
  body: string;
  created_at: string;
};

export const PROFILE_COLUMNS = "id, display_name, avatar_url, level, position";
