/** AetherIndustrial (industrial automation client of PurpleLab) — own design system.
 *  Dark steel + safety orange, Space Grotesk display, JetBrains Mono data, Inter body. Offline. */
module.exports = {
  content: ['web/aether/src/**/*.{html,php}'],
  theme: {
    extend: {
      colors: {
        steel: {
          50:'#f3f5f6',100:'#e2e6e9',200:'#c4ccd1',300:'#9aa6ae',400:'#6c7b85',
          500:'#4e5c66',600:'#3e4a53',700:'#333c44',800:'#242b31',900:'#161c21',950:'#0c1013'
        },
        safety: {
          50:'#fff3ec',100:'#ffe0cc',200:'#ffbf99',300:'#ff9a5e',400:'#ff7a33',
          500:'#f26322',600:'#d44e15',700:'#b03e12',800:'#8a3010'
        }
      },
      fontFamily: {
        display: ['"Space Grotesk"','ui-sans-serif','system-ui','sans-serif'],
        mono: ['"JetBrains Mono"','ui-monospace','SFMono-Regular','monospace'],
        sans: ['Inter','ui-sans-serif','system-ui','sans-serif']
      }
    }
  },
  plugins: []
}
