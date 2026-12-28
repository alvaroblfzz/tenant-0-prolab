/** KronoCapital (bank client of PurpleLab) — own design system.
 *  Navy + brass, Playfair Display headings, Inter body. Built offline. */
module.exports = {
  content: ['web/kronocapital/src/**/*.{html,php}'],
  theme: {
    extend: {
      colors: {
        ink: {
          50:'#eef2f8',100:'#d9e1ef',200:'#b4c4dd',300:'#8aa1c4',400:'#5e78a3',
          500:'#3f5a85',600:'#2f4669',700:'#253a57',800:'#1c2c43',900:'#122039',950:'#0a1526'
        },
        gold: {
          50:'#faf4e6',100:'#f3e6c6',200:'#e6cd92',300:'#d7b25f',
          400:'#c99f41',500:'#b4873c',600:'#8f6a2e',700:'#6f5225'
        },
        cream:'#faf8f3'
      },
      fontFamily: {
        display: ['"Playfair Display"','Georgia','ui-serif','serif'],
        sans: ['Inter','ui-sans-serif','system-ui','sans-serif']
      },
      boxShadow: {
        card: '0 1px 2px rgba(10,21,38,.06), 0 10px 30px -16px rgba(10,21,38,.28)',
        'card-hover': '0 2px 4px rgba(10,21,38,.08), 0 18px 44px -18px rgba(10,21,38,.35)'
      }
    }
  },
  plugins: []
}
