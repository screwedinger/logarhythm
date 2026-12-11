import { NextRequest, NextResponse } from "next/server";
import { serverClient } from "@/infrastructure/supabase/server";
import { supabaseConfig } from "@/infrastructure/supabase/config";

export const dynamic = "force-dynamic";

export async function GET(request: NextRequest) {
  const code = request.nextUrl.searchParams.get("code");
  let destination = "/login?error=oauth";
  if (code && supabaseConfig()) {
    const client = await serverClient();
    const { error } = await client.auth.exchangeCodeForSession(code);
    if (!error) destination = "/workspace";
  }
  const response = NextResponse.redirect(new URL(destination, request.nextUrl.origin));
  response.headers.set("Cache-Control", "private, no-store");
  response.headers.set("Referrer-Policy", "no-referrer");
  return response;
}
