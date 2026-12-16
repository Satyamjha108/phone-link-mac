package com.phonelink.mac

object OtpExtractor {
    private val keywordRegex = Regex(
        """\b(otp|code|verification|verify|pin|passcode|login|auth|security|2fa|password)\b""",
        RegexOption.IGNORE_CASE
    )
    private val digitsRegex = Regex("""\b(\d{4,8})\b""")

    fun extract(text: String): String? {
        if (text.isBlank()) return null
        if (!keywordRegex.containsMatchIn(text)) return null
        return digitsRegex.find(text)?.groupValues?.getOrNull(1)
    }
}
