/** Medisync Salud (health insurer client of PurpleLab) — own design system.
 *  White + teal, rounded, friendly. Plus Jakarta Sans display, Inter body. Offline. */
module.exports = {
  content: ['web/medisync/src/**/*.{html,php}'],
  theme: {
    extend: {
      colors: {
        teal: {
          50:'#eefcfa',100:'#d4f6f2',200:'#a9ece7',300:'#71ddd6',400:'#38c3bc',
          500:'#16a8a1',600:'#0c8782',700:'#0e6b68',800:'#105654',900:'#114846',950:'#04302f'
        }
      },
      fontFamily: {
        display: ['"Plus Jakarta Sans"','Inter','ui-sans-serif','system-ui','sans-serif'],
        sans: ['Inter','ui-sans-serif','system-ui','sans-serif']
      },
      boxShadow: {
        soft: '0 1px 2px rgba(17,72,70,.05), 0 12px 32px -16px rgba(17,72,70,.22)',
        'soft-hover': '0 2px 4px rgba(17,72,70,.07), 0 20px 46px -18px rgba(17,72,70,.30)'
      }
    }
  },
  plugins: []
}
