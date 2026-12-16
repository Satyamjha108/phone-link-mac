package com.phonelink.mac

import android.content.Context
import android.database.Cursor
import android.net.Uri
import android.provider.ContactsContract
import android.provider.Telephony

object SmsRepository {
    fun readRecentSms(context: Context, limit: Int = 200): List<SmsRecord> {
        val list = mutableListOf<SmsRecord>()
        val contactCache = mutableMapOf<String, String?>()
        try {
            val cursor: Cursor? = context.contentResolver.query(
                Telephony.Sms.CONTENT_URI,
                arrayOf(
                    Telephony.Sms._ID,
                    Telephony.Sms.THREAD_ID,
                    Telephony.Sms.ADDRESS,
                    Telephony.Sms.BODY,
                    Telephony.Sms.DATE,
                    Telephony.Sms.TYPE
                ),
                null,
                null,
                "${Telephony.Sms.DATE} DESC"
            )
            cursor?.use { c ->
                val idIdx = c.getColumnIndexOrThrow(Telephony.Sms._ID)
                val threadIdx = c.getColumnIndexOrThrow(Telephony.Sms.THREAD_ID)
                val addrIdx = c.getColumnIndexOrThrow(Telephony.Sms.ADDRESS)
                val bodyIdx = c.getColumnIndexOrThrow(Telephony.Sms.BODY)
                val dateIdx = c.getColumnIndexOrThrow(Telephony.Sms.DATE)
                val typeIdx = c.getColumnIndexOrThrow(Telephony.Sms.TYPE)

                while (c.moveToNext() && list.size < limit) {
                    val number = c.getString(addrIdx).orEmpty()
                    if (number.isEmpty()) continue
                    val contactName = contactCache.getOrPut(number) { resolveContactName(context, number) }
                    val msgType = c.getInt(typeIdx)
                    val isOutgoing = msgType == Telephony.Sms.MESSAGE_TYPE_SENT ||
                        msgType == Telephony.Sms.MESSAGE_TYPE_OUTBOX

                    list.add(
                        SmsRecord(
                            id = c.getString(idIdx).orEmpty(),
                            threadId = c.getString(threadIdx).orEmpty(),
                            phoneNumber = number,
                            contactName = contactName,
                            body = c.getString(bodyIdx).orEmpty(),
                            dateMs = c.getLong(dateIdx),
                            isOutgoing = isOutgoing
                        )
                    )
                }
            }
        } catch (_: SecurityException) {
            // READ_SMS not granted yet
        }
        return list.reversed()
    }

    fun resolveContactName(context: Context, phoneNumber: String): String? {
        if (phoneNumber.isEmpty()) return null
        return try {
            val uri = Uri.withAppendedPath(ContactsContract.PhoneLookup.CONTENT_FILTER_URI, Uri.encode(phoneNumber))
            context.contentResolver.query(
                uri,
                arrayOf(ContactsContract.PhoneLookup.DISPLAY_NAME),
                null,
                null,
                null
            )?.use {
                if (it.moveToFirst()) it.getString(0) else null
            }
        } catch (_: SecurityException) {
            null
        }
    }
}
