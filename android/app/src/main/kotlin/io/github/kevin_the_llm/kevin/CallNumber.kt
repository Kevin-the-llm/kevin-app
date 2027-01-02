package io.github.kevin_the_llm.kevin

/* A number from the contacts in the form that a call needs. */
object CallNumber {
    /* Digits, and after a pause (, or ;) the digits for a phone menu. Codes
     * that change the phone, like *#21#, are no call. */
    private val CALL = Regex("^\\+?[0-9]{2,20}([,;][0-9*#,;]*)?$")
    private val SEPARATORS = Regex("[\\s().\\-/\\u00A0\\u2010-\\u2015\\u202A-\\u202E]")

    /* [written] as the person saved it. With an extension in words in it
     * ("x12"), the phone's own form [normalized] is used. Null for neither. */
    fun dialable(written: String?, normalized: String?): String? {
        for (number in listOfNotNull(written, normalized)) {
            val plain = number.replace(SEPARATORS, "")
            if (CALL.matches(plain)) return plain
        }
        return null
    }
}
