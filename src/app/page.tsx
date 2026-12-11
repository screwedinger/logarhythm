import Link from "next/link";

export default function Home() {
  return (
    <div className="lr-public">
      <main className="mx-auto flex min-h-dvh max-w-5xl flex-col px-6 py-8 sm:px-12 sm:py-12">
        <header className="flex flex-wrap items-center justify-between gap-4">
          <span className="text-sm font-semibold tracking-tight">LogaRhythm</span>
        </header>
        <section className="flex flex-1 flex-col justify-center py-20 sm:py-28">
          <h1 className="lr-landing-title text-5xl font-semibold tracking-[-0.065em] sm:text-7xl lg:text-8xl">LogaRhythm.</h1>
          <p className="mt-6 max-w-lg text-lg leading-relaxed text-[#40594b] sm:text-xl">
            Personal nutrition and body-metrics tracking, built around real meals and everyday habits.
          </p>
          <div className="mt-8"><Link href="/login" className="lr-public-button">Sign in</Link></div>
        </section>
        <footer aria-hidden="true" className="border-t border-[#d5dfd0] pt-5"/>
      </main>
    </div>
  );
}
