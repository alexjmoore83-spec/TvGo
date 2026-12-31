package com.tvgo.app

import android.content.Context
import org.json.JSONObject

data class Channel(
    val id: String,
    val name: String,
    val country: String,
    val group: String,
    val language: String,
    val logo: String,
    val url: String,
    val cors: Boolean
) {
    val initials: String
        get() {
            val parts = name.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }
            return if (parts.size >= 2) {
                "${parts[0].first()}${parts[1].first()}".uppercase()
            } else {
                name.take(2).uppercase().ifEmpty { "TV" }
            }
        }
}

data class CountryMeta(
    val code: String,
    val name: String,
    val flag: String,
    val count: Int,
    val webCount: Int
)

data class CatalogData(
    val countries: List<CountryMeta>,
    val channels: List<Channel>
)

object CatalogLoader {
    fun loadFromAssets(context: Context): CatalogData {
        val raw = context.assets.open("channels.json").bufferedReader().use { it.readText() }
        val root = JSONObject(raw)

        val countriesArr = root.getJSONArray("countries")
        val countries = ArrayList<CountryMeta>(countriesArr.length())
        for (i in 0 until countriesArr.length()) {
            val obj = countriesArr.getJSONObject(i)
            countries.add(
                CountryMeta(
                    code = obj.optString("code"),
                    name = obj.optString("name"),
                    flag = obj.optString("flag", "🌍"),
                    count = obj.optInt("count"),
                    webCount = obj.optInt("webCount")
                )
            )
        }

        val chArr = root.getJSONArray("channels")
        val channels = ArrayList<Channel>(chArr.length())
        for (i in 0 until chArr.length()) {
            val obj = chArr.getJSONObject(i)
            channels.add(
                Channel(
                    id = obj.optString("id"),
                    name = obj.optString("name"),
                    country = obj.optString("country"),
                    group = obj.optString("group", "General"),
                    language = obj.optString("language", ""),
                    logo = obj.optString("logo", ""),
                    url = obj.optString("url"),
                    cors = obj.optBoolean("cors", false)
                )
            )
        }

        return CatalogData(countries = countries, channels = channels)
    }
}
