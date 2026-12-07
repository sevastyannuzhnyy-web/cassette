import SwiftUI

#if DEBUG
// Фикстуры экрана «Волна» для превью и тестов: 63 трека из прототипа (wave-pack/data.json),
// позиции на карте как в прототипе. В релизной сборке их нет.

enum WaveFixtures {
    nonisolated static let tracks: [WaveTrack] = [
        row("7bH2HmkyydN7gMLXPEe6qD", "God Gave Me Style", "50 Cent", "The Massacre", "al-7bH2HmkyydN7gMLXPEe6qD", 182, 0.773, 0.595, true, "С The Massacre, второго альбома 50 Cent, 2005. Новое для тебя, сервер скачал во FLAC."),
        row("0NwaqDTb3uqIAqZwD8nHhy", "Float On", "T-Dre, Delux, Cali Life Style", "Mexican Invasion", "al-0NwaqDTb3uqIAqZwD8nHhy", 323, 0.666, 0.29, true, "Новое для тебя: Яндекс подобрал под волну, сервер скачал во FLAC."),
        row("5UrScJXlxjo8WXjMP9UKgS", "Fuck Wit Dre Day (And Everybody's Celebratin')", "Dr. Dre, Snoop Dogg, RBX, Jewell", "The Chronic", "al-5UrScJXlxjo8WXjMP9UKgS", 291, 0.908, 0.572, true, "С The Chronic, 1992: Dr. Dre и Snoop Dogg, классика G-funk. Новое для тебя."),
        row("2WdX3rfA2oUXEKPEPC9MRT", "The House of the Rising Sun", "The Animals", "Rock 'n' Roll Teenager 1964 - EP", "al-2WdX3rfA2oUXEKPEPC9MRT", 268, 0.819, 0.317, true, "Народная песня, которую The Animals сделали хитом в 1964-м. Новое для тебя."),
        row("6R7D6PqA5wLNnWhUHtbZ48", "Who Got Da Props", "Black Moon, Smif-N-Wessun", "Enta Da Stage", "al-6R7D6PqA5wLNnWhUHtbZ48", 270, 0.856, 0.667, true, "Бруклин, 1993: дебют Black Moon, бит Da Beatminerz. По звуку рядом с «N.Y. State of Mind» Nas из твоей библиотеки."),
        row("5ItdhgKqqzG7OTjDSyNnQE", "resonance - midwest emo version", "Jacal", "resonance - midwest emo version", "al-5ItdhgKqqzG7OTjDSyNnQE", 219, 0.683, 0.469, true, "Новое для тебя: Яндекс подобрал под волну, сервер скачал во FLAC."),
        row("4z3Cw2Ze7OdScqlk3HnoDA", "93 'Til Infinity", "Souls Of Mischief", "93 'til Infinity", "al-4z3Cw2Ze7OdScqlk3HnoDA", 287, 0.719, 0.358, true, "Окленд, 1993: Souls of Mischief из Hieroglyphics, бит на сэмпле Billy Cobham. Тот же джазовый бум-бэп, что «Take You There» у тебя."),
        row("6jgxmghFu3CRKkckGFPdic", "Make You Whole (2021 Remaster)", "Andronicus", "Make You Whole", "al-6jgxmghFu3CRKkckGFPdic", 476, 0.94, 0.42, true, "Новое для тебя: Яндекс подобрал под волну, сервер скачал во FLAC."),
        row("33h13Qog3LuuiZloBr3OE3", "Sacteress Ⅰ", "新时代乐队", "音效测试天碟 2", "al-33h13Qog3LuuiZloBr3OE3", 300, 0.869, 0.074, true, "С китайского диска для проверки звука, 1995. Новое для тебя, во FLAC."),
        row("440XOeuCpqk0T9JeetsC2O", "Doomsday", "MF DOOM, MF Grimm", "Best of Mf", "al-440XOeuCpqk0T9JeetsC2O", 298, 0.45, 0.427, true, "Заглавная вещь Operation: Doomsday, 1999, бит на сэмпле Sade «Kiss of Life». DOOM у тебя есть: «Rapp Snitch Knishes»."),
        row("6VrlenozSQinAooU8PUnZs", "Don't Cry", "Guns N' Roses", "Use Your Illusion I", "al-6VrlenozSQinAooU8PUnZs", 284, 0.786, 0.265, true, "С Use Your Illusion I, 1991. По звуку рядом с Alice In Chains из твоей библиотеки."),
        row("51CvvUOH3g4GtB78R2xoyn", "Pull Ya Hoe Card", "Kam", "G-Funk Way of Life: Ghetto Hits", "al-51CvvUOH3g4GtB78R2xoyn", 263, 0.802, 0.638, true, "Новое для тебя: Яндекс подобрал под волну, сервер скачал во FLAC."),
        row("2z5swoIxaS9DdiaHyDcACq", "デディケイテッド", "Lil' 1/2 Dead", "The Dead Has Arisen", "al-2z5swoIxaS9DdiaHyDcACq", 324, 0.631, 0.503, true, "Новое для тебя: Яндекс подобрал под волну, сервер скачал во FLAC."),
        row("0pEwnlRLgUk0TW17uP54hU", "Kozmic Flush", "Skee Mask", "Compro", "al-0pEwnlRLgUk0TW17uP54hU", 323, 0.885, 0.617, true, "Skee Mask, продюсер из Мюнхена, альбом Compro 2018 года. Новое для тебя."),
        row("284jSrqmdj3K1NciCH0XTJ", "Take You There", "Pete Rock & C.L. Smooth, Pete Rock", "The Main Ingredient", "al-284jSrqmdj3K1NciCH0XTJ", 285, 0.353, 0.414, false, "Из твоей библиотеки: The Main Ingredient, Pete Rock & C.L. Smooth."),
        row("6ltXRKR02ASqldPgOmOK2R", "Hey Lover", "LL COOL J, Boyz II Men", "Mr. Smith (Deluxe Edition)", "al-6ltXRKR02ASqldPgOmOK2R", 284, 0.58, 0.19, true, "Mr. Smith, 1995: LL Cool J и Boyz II Men на сэмпле Майкла Джексона «The Lady in My Life». Новое для тебя."),
        row("7Bv57mRbt3eevn8Zd5GP4M", "The L.A. Song", "People Under The Stairs", "O.S.T.", "al-7Bv57mRbt3eevn8Zd5GP4M", 267, 0.96, 0.529, true, "Лос-Анджелес, O.S.T. 2003 года. Тот же сэмпловый бум-бэп, что Pete Rock у тебя."),
        row("5pKIwBYMcwR9tZQHK4wapR", "ザッツ・ホワット・ユー・ゲット", "Lil' 1/2 Dead", "The Dead Has Arisen", "al-2z5swoIxaS9DdiaHyDcACq", 250, 0.835, 0.448, true, "Новое для тебя: Яндекс подобрал под волну, сервер скачал во FLAC."),
        row("6oyYTMeDofeW1GMwO41tyb", "Do You Understand? (SCAM Remix)", "Thrust, Scam", "Do You Understand? (SCAM Remix)", "al-6oyYTMeDofeW1GMwO41tyb", 251, 0.924, 0.766, true, "Новое для тебя: Яндекс подобрал под волну, сервер скачал во FLAC."),
        row("78eNNBYjC4qeNdtyBwpzZs", "Wicked Game (из сериала «Друзья»)", "Chris Isaak", "Best Of Chris Isaak", "al-78eNNBYjC4qeNdtyBwpzZs", 287, 0.618, 0.135, true, "Хит Криса Айзека 1989 года. Новое для тебя, во FLAC."),
        row("3h9MD8fVYJWNfZfT3vhYTO", "Behind With The Rent", "Mark Knopfler", "Kill To Get Crimson", "al-3h9MD8fVYJWNfZfT3vhYTO", 289, 0.596, 0.212, true, "Марк Нопфлер, бывший лидер Dire Straits, Kill To Get Crimson 2007 года. Новое для тебя."),
        row("28WZ6WRcz7lTsErFToz3IM", "Comfortably Numb", "Pink Floyd", "The Wall", "al-28WZ6WRcz7lTsErFToz3IM", 382, 0.55, 0.111, true, "The Wall, 1979: два соло Гилмора. «Shine On You Crazy Diamond» у тебя уже есть."),
        row("3y92V4gXUiEkni5kOebHxC", "A Horse With No Name", "America", "America", "al-3y92V4gXUiEkni5kOebHxC", 252, 0.703, 0.241, true, "America, 1971: эту песню часто принимали за Нила Янга. Новое для тебя."),
        row("24ZrNN8cRMYvak0xwrur3x", "Here I Come", "Kunfu, POSTPARTUM., Eto Paranoia", "Attacking With The Smoothness", "al-24ZrNN8cRMYvak0xwrur3x", 200, 0.733, 0.74, true, "Новое для тебя: Яндекс подобрал под волну, сервер скачал во FLAC."),
        row("68PVzLj54KAR7esJ05vyAT", "I Get Physical", "Pete Rock & C.L. Smooth, Pete Rock", "The Main Ingredient", "al-284jSrqmdj3K1NciCH0XTJ", 304, 0.496, 0.704, true, "С того же The Main Ingredient, что «Take You There» в твоей библиотеке."),
        row("6uXTuIuVV8axlYWFYFCV4v", "The Loc Is On His Own", "Jayo Felony", "Take A Ride", "al-6uXTuIuVV8axlYWFYFCV4v", 225, 0.756, 0.691, true, "Jayo Felony из Сан-Диего. Новое для тебя, сервер скачал во FLAC."),
        row("2kKVaNReaOD33iE4ZDcQmN", "The Four Horsemen (из фильма «Люди Икс: Апокалипсис»)", "Metallica", "Kill 'Em All (2016 Deluxe Edition / Remastered)", "al-2kKVaNReaOD33iE4ZDcQmN", 433, 0.102, 0.848, false, "Из твоей библиотеки: Kill ’Em All, первый альбом Metallica, 1983."),
        row("7vGAEdP5Nit6k8S5fZPEUM", "Master of Puppets", "Metallica", "Master of Puppets (Deluxe Box Set)", "al-7vGAEdP5Nit6k8S5fZPEUM", 515, 0.074, 0.939, false, "Из твоей библиотеки: заглавная вещь Master of Puppets, 1986, восемь с половиной минут."),
        row("6uxerwsj2W0XOH1dU079UL", "The Dying Song (Time To Sing)", "Slipknot", "The End, So Far", "al-6uxerwsj2W0XOH1dU079UL", 204, 0.31, 0.828, false, "Из твоей библиотеки: The End, So Far, 2022."),
        row("47iTLVR14e2Vta7N87XYTR", "Duality", "Slipknot", "Vol. 3 The Subliminal Verses", "al-47iTLVR14e2Vta7N87XYTR", 253, 0.117, 0.919, false, "Из твоей библиотеки: Vol. 3: (The Subliminal Verses), 2004."),
        row("4ke7RzfpCyVIDGgEFbi8nM", "Given Up", "LINKIN PARK", "Minutes to Midnight", "al-4ke7RzfpCyVIDGgEFbi8nM", 189, 0.336, 0.898, false, "Из твоей библиотеки: Minutes to Midnight, 2007."),
        row("4g75t9nVZy2Yp3uURATAXl", "Forgotten", "LINKIN PARK", "Hybrid Theory", "al-4g75t9nVZy2Yp3uURATAXl", 194, 0.13, 0.789, false, "Из твоей библиотеки: Hybrid Theory, 2000, дебют Linkin Park."),
        row("45VMceKkSbV7YA3Hrq9QbF", "Shine On You Crazy Diamond (Parts 1 - 5) (2011 - Remaster)", "Pink Floyd", "The Discovery Boxset (2011 - Remaster)", "al-45VMceKkSbV7YA3Hrq9QbF", 810, 0.36, 0.061, false, "Из твоей библиотеки: посвящение Сиду Барретту, первые пять частей."),
        row("4vFeJe7ZYXbTTpZ090Q3EV", "Eclipse", "Pink Floyd", "The Dark Side of the Moon (50th Anniversary) [Remastered]", "al-4vFeJe7ZYXbTTpZ090Q3EV", 127, 0.267, 0.29, false, "Из твоей библиотеки: финал The Dark Side of the Moon."),
        row("6nzJdCQEMfhDwUY5l5NvJL", "Killer Queen", "Queen", "Sheer Heart Attack (Deluxe Edition)", "al-6nzJdCQEMfhDwUY5l5NvJL", 181, 0.283, 0.362, false, "Из твоей библиотеки: Sheer Heart Attack, 1974."),
        row("57mJPDhyzkpGVfaKos6A1O", "By the Way", "Red Hot Chili Peppers", "By the Way", "al-57mJPDhyzkpGVfaKos6A1O", 217, 0.375, 0.633, false, "Из твоей библиотеки: заглавная вещь By the Way, 2002."),
        row("5QZRPObdn96qRpajI1kmkV", "Give It Away", "Red Hot Chili Peppers", "Blood Sugar Sex Magik", "al-5QZRPObdn96qRpajI1kmkV", 283, 0.093, 0.747, false, "Из твоей библиотеки: Blood Sugar Sex Magik, 1991, продюсер Рик Рубин."),
        row("6aslZZAOxWGDq1SNWiaOkZ", "Rapp Snitch Knishes", "MF DOOM, Mr. Fantastik", "MM..FOOD", "al-6aslZZAOxWGDq1SNWiaOkZ", 173, 0.291, 0.461, false, "Из твоей библиотеки: MM..FOOD, 2004."),
        row("4ncmz8o1lIaIr2mD6fToKE", "Christian Woman (Edit)", "Type O Negative", "The Best of Type O Negative", "al-4ncmz8o1lIaIr2mD6fToKE", 268, 0.159, 0.219, false, "Из твоей библиотеки: впервые вышла на Bloody Kisses, 1993."),
        row("0MoVkV9UAUQWCRBo2G7PPx", "Haunted", "Type O Negative", "October Rust", "al-0MoVkV9UAUQWCRBo2G7PPx", 607, 0.184, 0.119, false, "Из твоей библиотеки: October Rust, 1996, десять минут."),
        row("2IEicEis2UbiXEXkRZFCKO", "Потерянный рай", "Ария", "2000 и одна ночь", "al-2IEicEis2UbiXEXkRZFCKO", 357, 0.151, 0.319, false, "Из твоей библиотеки."),
        row("4zRLSJEoJoQ34DmkSMD0ec", "Angry Again", "Megadeth", "Greatest Hits: Back to the Start", "al-4zRLSJEoJoQ34DmkSMD0ec", 227, 0.124, 0.803, false, "Из твоей библиотеки: Megadeth записали её для «Последнего киногероя», 1993."),
        row("5NW5oe5Y8OqOeAzGRTPD7z", "À Tout Le Monde (Set Me Free)", "Megadeth", "United Abominations", "al-5NW5oe5Y8OqOeAzGRTPD7z", 249, 0.241, 0.386, false, "Из твоей библиотеки: перезапись 2007 года с Кристиной Скаббиа."),
        row("5vCUUxp5g2U2ogTVwY9n0F", "Man in the Box", "Alice In Chains", "Facelift", "al-5vCUUxp5g2U2ogTVwY9n0F", 285, 0.171, 0.649, false, "Из твоей библиотеки: Facelift, 1990."),
        row("0wjuagUDLAOhxZeRDUeFpi", "Down In a Hole", "Alice In Chains", "Dirt (Remastered)", "al-0wjuagUDLAOhxZeRDUeFpi", 338, 0.05, 0.182, false, "Из твоей библиотеки: Dirt, 1992."),
        row("2LwSJT0cLUJMUr1QWU81K0", "Live In A Hole", "Pantera", "Vulgar Display of Power (Deluxe)", "al-2LwSJT0cLUJMUr1QWU81K0", 302, 0.4, 0.864, false, "Из твоей библиотеки."),
        row("4YsGGE6gfo7ZLwufvjUpmC", "Walk (Cervical Dub Extended)", "Pantera", "Walk EP", "al-4YsGGE6gfo7ZLwufvjUpmC", 401, 0.11, 0.678, false, "Из твоей библиотеки."),
        row("1Tc5tXRThun3drpYm5jKRH", "Still", "Foo Fighters", "In Your Honor", "al-1Tc5tXRThun3drpYm5jKRH", 313, 0.233, 0.158, false, "Из твоей библиотеки: акустический диск In Your Honor, 2005."),
        row("42yxfPIqplUdk667ooh6EO", "Everlong", "Foo Fighters", "The Colour And The Shape", "al-42yxfPIqplUdk667ooh6EO", 251, 0.226, 0.713, false, "Из твоей библиотеки: The Colour and the Shape, 1997."),
        row("3bHBkSxQpifMC2TfYjjdlF", "N.Y. State of Mind", "Nas", "Illmatic", "al-3bHBkSxQpifMC2TfYjjdlF", 294, 0.177, 0.429, false, "Из твоей библиотеки: Illmatic, 1994, бит DJ Premier."),
        row("33ZNNQF6ck6YWUfQfkVgU2", "N.Y. State of Mind, Pt. ll", "Nas", "I Am...", "al-33ZNNQF6ck6YWUfQfkVgU2", 216, 0.369, 0.479, false, "Из твоей библиотеки: продолжение с I Am…, 1999."),
        row("7u9TrvvIl7qDOJmVBuIx5F", "Forest", "System Of A Down", "Toxicity", "al-7u9TrvvIl7qDOJmVBuIx5F", 240, 0.212, 0.729, false, "Из твоей библиотеки: Toxicity, 2001."),
        row("0fXEYKlJEsWtjJWUMcfber", "B.Y.O.B.", "System Of A Down", "Mezmerize", "al-0fXEYKlJEsWtjJWUMcfber", 255, 0.329, 0.882, false, "Из твоей библиотеки: Mezmerize, 2005."),
        row("4Afs3NXo1TFKZKpD1mo2QY", "Be Quiet And Drive (Far Away) (Remastered Acoustic)", "Deftones", "B-Sides & Rarities", "al-4Afs3NXo1TFKZKpD1mo2QY", 272, 0.191, 0.102, false, "Из твоей библиотеки: акустическая версия с B-Sides & Rarities."),
        row("71ahOesEPDyGHQxiuWJSlJ", "Knife Prty (LP Version)", "Deftones", "The Studio Album Collection", "al-71ahOesEPDyGHQxiuWJSlJ", 289, 0.086, 0.664, false, "Из твоей библиотеки: впервые вышла на White Pony, 2000."),
        row("5RugIzF84mIlGLptKAsX8m", "United In Grief", "Kendrick Lamar", "Mr. Morale & The Big Steppers", "al-5RugIzF84mIlGLptKAsX8m", 255, 0.059, 0.578, false, "Из твоей библиотеки: открывает Mr. Morale & The Big Steppers, 2022."),
        row("0qtFitrTw7NpQumlScmr1k", "The Writing on the Wall", "Iron Maiden", "Senjutsu", "al-0qtFitrTw7NpQumlScmr1k", 374, 0.067, 0.597, false, "Из твоей библиотеки: Senjutsu, 2021."),
        row("2zFmYuG5w6v5cWUyiP8ckD", "Caught Somewhere In Time", "Iron Maiden", "Somewhere In Time", "al-2zFmYuG5w6v5cWUyiP8ckD", 447, 0.144, 0.772, false, "Из твоей библиотеки: заглавная вещь Somewhere in Time, 1986."),
        row("5DIf6iHGcfaezVdrBW3uEi", "Clint Eastwood", "Gorillaz", "Gorillaz", "al-5DIf6iHGcfaezVdrBW3uEi", 343, 0.218, 0.339, false, "Из твоей библиотеки: первый сингл Gorillaz, 2001."),
        row("3kp4LILGMhQtNCmvjLgkxF", "Feel Good Inc. (feat. David Jolicoeur, Kelvin Mercer & Vincent Mason)", "Gorillaz & De La Soul", "Demon Days", "al-3kp4LILGMhQtNCmvjLgkxF", 221, 0.2, 0.494, false, "Из твоей библиотеки: Demon Days, 2005, с De La Soul."),
        row("6AOsKW88fqvcki6mgrUFNc", "Wonderwall", "Oasis", "Time Flies...1994-2009", "al-6AOsKW88fqvcki6mgrUFNc", 260, 0.344, 0.271, false, "Из твоей библиотеки: впервые вышла на (What’s the Story) Morning Glory?, 1995."),
        row("65V76FyQb6LQgr51unv1f4", "Dive (Smart Sessions)", "Nirvana", "Nevermind (Super Deluxe Edition)", "al-65V76FyQb6LQgr51unv1f4", 234, 0.382, 0.693, false, "Из твоей библиотеки: запись 1990 года на Smart Studios с Бутчем Вигом."),
        row("00xx9EhhoZWLkgXH9BRefI", "Rape Me (2023 Remaster)", "Nirvana", "In Utero (30th Anniversary Super Deluxe)", "al-00xx9EhhoZWLkgXH9BRefI", 170, 0.138, 0.561, false, "Из твоей библиотеки: In Utero, 1993."),
    ]

    nonisolated static let queueIds: [String] = ["7bH2HmkyydN7gMLXPEe6qD", "0NwaqDTb3uqIAqZwD8nHhy", "5UrScJXlxjo8WXjMP9UKgS", "2WdX3rfA2oUXEKPEPC9MRT", "6R7D6PqA5wLNnWhUHtbZ48", "5ItdhgKqqzG7OTjDSyNnQE", "4z3Cw2Ze7OdScqlk3HnoDA", "6jgxmghFu3CRKkckGFPdic", "33h13Qog3LuuiZloBr3OE3", "440XOeuCpqk0T9JeetsC2O", "6VrlenozSQinAooU8PUnZs", "51CvvUOH3g4GtB78R2xoyn", "2z5swoIxaS9DdiaHyDcACq", "0pEwnlRLgUk0TW17uP54hU", "284jSrqmdj3K1NciCH0XTJ", "6ltXRKR02ASqldPgOmOK2R", "7Bv57mRbt3eevn8Zd5GP4M", "5pKIwBYMcwR9tZQHK4wapR", "6oyYTMeDofeW1GMwO41tyb", "78eNNBYjC4qeNdtyBwpzZs", "3h9MD8fVYJWNfZfT3vhYTO", "28WZ6WRcz7lTsErFToz3IM", "3y92V4gXUiEkni5kOebHxC", "24ZrNN8cRMYvak0xwrur3x", "68PVzLj54KAR7esJ05vyAT", "6uXTuIuVV8axlYWFYFCV4v"]

    /// Курс «как обычно».
    static let home = WaveCourse(x: 0.727, y: 0.438, label: "как обычно")

    nonisolated private static func row(_ id: String, _ title: String, _ artist: String, _ album: String, _ albumId: String,
                            _ duration: Int, _ x: Double, _ y: Double, _ isNew: Bool, _ why: String) -> WaveTrack {
        WaveTrack(id: id, title: title, artist: artist, album: album, albumId: albumId, coverArt: nil,
                  duration: duration, x: x, y: y, energySource: isNew ? .yandex : .audiomuse, isNew: isNew, why: why)
    }

    nonisolated static func track(_ id: String) -> WaveTrack { tracks.first { $0.id == id }! }
    nonisolated static func queued(_ i: Int) -> WaveTrack { track(queueIds[i]) }

    /// Карта: альбомы с центром по их трекам, границы по облаку.
    static let map: WaveMap = {
        var order: [String] = []
        var groups: [String: [WaveTrack]] = [:]
        for t in tracks {
            if groups[t.albumId] == nil { order.append(t.albumId) }
            groups[t.albumId, default: []].append(t)
        }
        let albums = order.map { id -> WaveMapAlbum in
            let ts = groups[id]!
            return WaveMapAlbum(albumId: id, coverArt: nil, artist: ts[0].firstArtist, album: ts[0].album,
                                x: ts.map(\.x).reduce(0, +) / Double(ts.count),
                                y: ts.map(\.y).reduce(0, +) / Double(ts.count), trackCount: ts.count)
        }
        let xs = albums.map(\.x), ys = albums.map(\.y)
        return WaveMap(albums: albums, bounds: WaveBounds(minX: xs.min()!, maxX: xs.max()!, minY: ys.min()!, maxY: ys.max()!))
    }()

    /// Сессия прототипа: сыграно Q0, пропущен Q1, лайк Q2, сыграно Q3, сейчас Q4 (Black Moon).
    static let history: [WaveStep] = [
        step(0, .played), step(1, .skipped), step(2, .liked), step(3, .played),
    ]

    static func step(_ i: Int, _ reaction: WaveStep.Reaction) -> WaveStep {
        let t = queued(i)
        return WaveStep(id: t.id, x: t.x, y: t.y, reaction: reaction)
    }

    static func state(course: WaveCourse = home, isDefault: Bool = true, from index: Int = 4, queue: [WaveTrack]? = nil,
                      history: [WaveStep] = history, answer: String? = nil, answerTrackIds: [String] = []) -> WaveState {
        WaveState(course: course, isDefault: isDefault,
                  queue: queue ?? queueIds[index...].map(track),
                  history: history, answer: answer, answerTrackIds: answerTrackIds,
                  tune: WaveTune(flow: 0.3, novelty: 0.2))
    }

    // MARK: Состояния экрана

    static let start = WaveScreenData(phase: .idle, map: map, state: state(from: 0, history: []))
    static let loading = WaveScreenData(phase: .loading, map: map, state: state(from: 0, history: []))
    static let playing = WaveScreenData(phase: .ready, map: map, state: state(), isPlayingWave: true)
    static let liked = WaveScreenData(phase: .ready, map: map, state: state(history: history + [step(4, .liked)]), isPlayingWave: true)
    static let failed = WaveScreenData(
        phase: .failed("Navidrome не отвечает с 21:14, трек встал на 1:12. Лайки сохраню и отправлю, когда связь вернётся."),
        map: map, state: state(), isPlayingWave: true
    )
    /// «Энергичнее» на шаг: курс выше, «Как обычно» видна.
    static let steered = WaveScreenData(
        phase: .ready, map: map,
        state: state(course: WaveCourse(x: 0.727, y: 0.588, label: "энергичнее"), isDefault: false),
        isPlayingWave: true
    )
    /// Ответ Claude на «что-то злое для зала»: очередь повернула к тяжёлому.
    static let answered: WaveScreenData = {
        let heavy = ["2kKVaNReaOD33iE4ZDcQmN", "47iTLVR14e2Vta7N87XYTR", "4zRLSJEoJoQ34DmkSMD0ec", "7vGAEdP5Nit6k8S5fZPEUM"]
        let answer = "Тяжёлое и быстрое из твоей библиотеки. Начну с Metallica «The Four Horsemen», "
            + "потом Slipknot «Duality» и Megadeth «Angry Again»."
        return WaveScreenData(
            phase: .ready, map: map,
            state: state(course: WaveCourse(x: 0.16, y: 0.86, label: "«что-то злое для зала»"), isDefault: false,
                         queue: [queued(4)] + heavy.map(track), answer: answer, answerTrackIds: Array(heavy.prefix(3))),
            isPlayingWave: true
        )
    }()
    /// Просьбу не поняли: курс прежний, в ответе подсказка, как сказать.
    static let notUnderstood = WaveScreenData(
        phase: .ready, map: map,
        state: state(answer: "Не понял, куда повернуть. Скажи настроение («злее», «тише»), занятие («под учёбу») или исполнителя."),
        isPlayingWave: true
    )
    /// Точку тянут к «Только моё»: черновик курса.
    static let dragging = WaveScreenData(phase: .ready, map: map, state: state(), draft: WavePoint(x: 0.3, y: 0.75), isPlayingWave: true)
    /// Ждём ответа Claude.
    static let asking = WaveScreenData(phase: .ready, map: map, state: state(), isAsking: true, isPlayingWave: true)

    static let all: [(name: String, data: WaveScreenData)] = [
        ("start", start), ("loading", loading), ("playing", playing), ("liked", liked), ("error", failed),
        ("steer", steered), ("answer", answered), ("not-understood", notUnderstood), ("asking", asking),
    ]

    /// Плеер на 1:12 из 4:30; при ошибке сервера трек встал.
    static func player(playing: Bool = true) -> PlayerState {
        let p = PlayerState()
        p.playbackState = playing ? .playing : .paused
        p.position = 72
        p.duration = 270
        return p
    }

    /// Комната Black Moon (#260906 → #140201, акцент #FD9788).
    static let palette = WaveRoomPalette(red: 0.85, green: 0.22, blue: 0.16)
}

#Preview("Волна, Mac") {
    WaveScreenContent(data: WaveFixtures.playing, actions: WaveActions(), player: WaveFixtures.player(),
                      palette: WaveFixtures.palette, style: .wide)
        .frame(width: 1440, height: 900)
}

#Preview("Волна, старт") {
    WaveScreenContent(data: WaveFixtures.start, actions: WaveActions(), player: nil, palette: .neutral, style: .wide)
        .frame(width: 1440, height: 900)
}

#Preview("Волна, iPhone") {
    WaveScreenContent(data: WaveFixtures.playing, actions: WaveActions(), player: WaveFixtures.player(),
                      palette: WaveFixtures.palette, style: .compact)
        .frame(width: 402, height: 874)
}

#Preview("Курс волны") {
    WaveCourseSheet(data: WaveFixtures.answered, actions: WaveActions(), palette: WaveFixtures.palette)
        .frame(width: 402, height: 818)
}
#endif
