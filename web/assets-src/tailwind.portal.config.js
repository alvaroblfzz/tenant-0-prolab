// Build input for web/portal/src/assets/app.css. Mirrors the Tailwind theme the
// portal pages used inline before the CDN was vendored for the air-gapped lab.
// Rebuild with web/assets-src/build.sh (run from the repo root).
module.exports = {
  content: ['web/portal/src/**/*.{html,php}'],
  theme: { extend: {
    fontFamily: {
      sans: ['Inter', 'system-ui', 'sans-serif'],
      display: ['Plus Jakarta Sans', 'system-ui', 'sans-serif'],
    },
    colors: {
      purplecorp: { 950:'#240440',900:'#3B0764',800:'#581C87',700:'#6B21A8',600:'#7E22CE',100:'#F3E8FF',50:'#FAF5FF' },
      slatecorp:  { 900:'#0F172A',700:'#334155',500:'#64748B',200:'#E2E8F0',100:'#F1F5F9',50:'#F8FAFC' },
    },
    boxShadow: {
      card: '0 1px 3px 0 rgba(15,23,42,0.04), 0 8px 24px -4px rgba(59,7,100,0.06)',
      'card-hover': '0 10px 30px -5px rgba(59,7,100,0.12), 0 4px 10px -2px rgba(15,23,42,0.04)',
    },
  }},
};
