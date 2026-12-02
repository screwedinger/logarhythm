export default function Home() {
  return (
    <main className="mx-auto flex min-h-dvh max-w-5xl flex-col px-6 py-8 sm:px-12 sm:py-12">
      <header className="flex flex-wrap items-center justify-between gap-4">
        <span className="text-sm font-semibold tracking-tight">LogaRhythm</span>
        <span className="rounded-full border border-[#b8cdb9] px-3 py-1 text-xs font-medium text-[#28533b]">
          <span aria-hidden="true" className="mr-2 inline-block size-2 rounded-full bg-[#328052]" />
          Operational
        </span>
      </header>
      <section className="flex flex-1 flex-col justify-center py-20 sm:py-28">
        <p className="mb-5 text-xs font-semibold uppercase tracking-[0.2em] text-[#40664c]">Foundation / F0.3</p>
        <h1 className="text-5xl font-semibold tracking-[-0.065em] sm:text-7xl lg:text-8xl">LogaRhythm.</h1>
        <p className="mt-6 max-w-lg text-lg leading-relaxed text-[#40594b] sm:text-xl">
          Personal nutrition and body-metrics tracking, built around real meals and everyday habits.
        </p>
        <p className="mt-8 text-sm text-[#40594b]">The application foundation is running. Tracking features are not available yet.</p>
      </section>
      <footer className="border-t border-[#d5dfd0] pt-5 text-xs text-[#40594b]">Private by design · Foundation release</footer>
    </main>
  );
}
