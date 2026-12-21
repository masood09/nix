"""Run with: nix shell nixpkgs#python3 --command python3 -B rules_test.py"""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "plugin.video.homerows"))
import rules  # noqa: E402


def ep(show, season, number, played="", count=0):
    return {"tvshowid": show, "season": season, "episode": number, "lastplayed": played, "playcount": count}


class Rows(unittest.TestCase):
    def test_a_show_appears_once_with_its_latest_episode(self):
        rows = rules.continue_watching([], [ep(1, 1, 3, "2026-01-01"), ep(1, 2, 10, "2026-03-01"), ep(1, 2, 4, "2026-02-01")], {})
        self.assertEqual([(2, 10)], [rules.order(e) for e in rows])

    def test_movies_and_shows_share_the_row_newest_first(self):
        film = {"movieid": 5, "lastplayed": "2026-02-01"}
        rows = rules.continue_watching([film], [ep(1, 1, 1, "2026-03-01"), ep(2, 1, 1, "2026-01-01")], {})
        self.assertEqual(["2026-03-01", "2026-02-01", "2026-01-01"], [r["lastplayed"] for r in rows])

    def test_an_old_half_watched_episode_is_dropped_once_the_show_moved_on(self):
        self.assertEqual([], rules.continue_watching([], [ep(1, 1, 3, "2026-01-01")], {1: "2026-02-01"}))

    def test_following_crosses_seasons_and_skips_specials(self):
        all_ = [ep(1, 0, 1), ep(1, 1, 9), ep(1, 1, 10), ep(1, 2, 1)]
        self.assertEqual((2, 1), rules.order(rules.following(all_, ep(1, 1, 10))))
        self.assertIsNone(rules.following(all_, ep(1, 2, 1)))

    def test_next_episode_follows_the_one_finished_last(self):
        all_ = [ep(1, 1, 1), ep(1, 1, 2, "2026-01-02", 1), ep(1, 1, 3, "2026-01-01", 1), ep(1, 1, 4)]
        self.assertEqual((1, 4), rules.order(rules.next_episode(all_)))
        self.assertIsNone(rules.next_episode([ep(1, 1, 1)]))


class Person(unittest.TestCase):
    def test_a_title_appears_once_with_every_character_most_voted_first(self):
        def credit(number, votes, character):
            return {"mediaType": "movie", "id": number, "voteCount": votes, "character": character}

        rows = rules.appearances([credit(1, 5, "Ann"), credit(2, 9, "Bo"), credit(1, 5, "Cy")])
        self.assertEqual([(2, "Bo"), (1, "Ann, Cy")], [(c["id"], who) for c, who in rows])
        jobs = rules.appearances([{"mediaType": "tv", "id": 3, "job": "Director"}, {"mediaType": "tv", "id": 3, "job": "Writer"}], "job")
        self.assertEqual(["Director, Writer"], [what for _, what in jobs])


class Files(unittest.TestCase):
    def test_an_episodes_own_number_is_not_its_shows(self):
        show, episode = "a" * 32, "b" * 32
        self.assertEqual(episode, rules.item_id("plugin://plugin.video.jellyfin/%s/%s/?filename=x&id=%s&mode=play" % ("c" * 32, show, episode)))

    def test_a_file_is_described_by_logos_and_languages(self):
        streams = [
            {"Type": "Video", "Width": 3840, "Height": 1600, "Codec": "hevc", "VideoRangeType": "DOVIWithHDR10"},
            {"Type": "Audio", "Codec": "truehd", "Channels": 8, "Language": "eng", "DisplayTitle": "TrueHD Atmos 7.1", "IsDefault": True},
            {"Type": "Audio", "Codec": "ac3", "Channels": 6, "Language": "fre"},
        ] + [{"Type": "Subtitle", "Language": code} for code in ("eng", "eng", "spa", "fre", "ger", "ita")]
        self.assertEqual(
            {"resolution": "4k", "hdr": "dolbyvision", "vcodec": "hevc", "acodec": "truehd", "channels": "8", "atmos": "yes",
             "language": "English, French", "subtitles": "English, Spanish +3"},
            rules.describe(streams),
        )


class Seasons(unittest.TestCase):
    def test_specials_come_last_and_empty_seasons_are_left_out(self):
        seasons = [{"seasonNumber": 0, "episodeCount": 2}, {"seasonNumber": 1, "episodeCount": 3}, {"seasonNumber": 2, "episodeCount": 0}]
        self.assertEqual([1, 3, 0], rules.season_numbers(seasons, [ep(1, 3, 1)]))

    def test_each_listed_episode_carries_the_librarys_copy(self):
        rows = rules.merge_episodes([{"episodeNumber": 1, "name": "A"}, {"episodeNumber": 2, "name": "B"}], [ep(1, 1, 2), ep(1, 1, 5)])
        self.assertEqual([(1, False), (2, True), (5, True)], [(r["number"], r["here"] is not None) for r in rows])


class Requests(unittest.TestCase):
    def test_a_title_is_found_by_its_own_number_not_its_librarys(self):
        library, title = "a" * 32, "b" * 32
        self.assertEqual(title, rules.jellyfin_id("plugin://plugin.video.jellyfin/%s/%s/" % (library, title)))
        self.assertEqual(title, rules.jellyfin_id("plugin://plugin.video.jellyfin/%s/?filename=x.mkv&id=%s&dbid=1" % (library, title)))
        self.assertEqual("", rules.jellyfin_id("/media/film.mkv"))

    def test_only_seasons_nobody_asked_for_can_be_requested(self):
        show = {
            "seasons": [{"seasonNumber": n} for n in range(5)],
            "mediaInfo": {
                "seasons": [{"seasonNumber": 1, "status": rules.AVAILABLE}, {"seasonNumber": 4, "status": 1}],
                "requests": [{"status": 2, "seasons": [{"seasonNumber": 2}]}, {"status": 3, "seasons": [{"seasonNumber": 3}]}],
            },
        }
        self.assertEqual([3, 4], [s["seasonNumber"] for s in rules.open_seasons(show)])

    def test_a_show_seerr_does_not_know_is_open_except_specials(self):
        self.assertEqual([{"seasonNumber": 1}], rules.open_seasons({"seasons": [{"seasonNumber": 0}, {"seasonNumber": 1}]}))

    def test_deleted_titles_can_be_requested_again(self):
        self.assertTrue(rules.requestable(7))
        self.assertFalse(rules.requestable(rules.BLOCKLISTED))


class Facts(unittest.TestCase):
    def test_a_film_reads_run_time_genres_and_date(self):
        film = {"runtime": 167, "genres": [{"name": "Science Fiction"}, {"name": "Adventure"}], "releaseDate": "2024-02-27"}
        self.assertEqual("2h 47m  ·  Science Fiction, Adventure  ·  February 27, 2024", rules.facts_line("movie", film))

    def test_a_series_reads_seasons_genres_date_and_state(self):
        show = {"numberOfSeasons": 8, "genres": [{"name": "Comedy"}, {"name": "Crime"}], "firstAirDate": "2013-09-17", "status": "Ended"}
        self.assertEqual("8 Seasons  ·  Comedy, Crime  ·  September 17, 2013  ·  Ended", rules.facts_line("tv", show))

    def test_a_whole_hour_has_no_minutes(self):
        self.assertEqual("2h", rules.running_time(120))


class Availability(unittest.TestCase):
    def test_a_title_in_the_library_is_owned_whatever_seerr_says(self):
        here, state = rules.availability({"status": 1}, 42)
        self.assertEqual(("owned", "In Your Library"), (rules.badge(here, state), state))

    def test_a_title_seerr_has_marked_available_is_owned(self):
        self.assertTrue(rules.availability({"status": rules.AVAILABLE}, 0)[0])

    def test_a_partly_here_title_is_here_but_says_so(self):
        here, state = rules.availability({"status": rules.PARTIAL}, 7)
        self.assertEqual((True, "Partly Here"), (here, state))

    def test_an_unknown_title_has_no_badge(self):
        here, state = rules.availability({"status": 1}, 0)
        self.assertEqual(("", ""), (rules.badge(here, state), state))

    def test_a_requested_title_is_wanted(self):
        here, state = rules.availability({"status": rules.PENDING}, 0)
        self.assertEqual("wanted", rules.badge(here, state))

    def test_the_short_line_names_year_kind_and_state(self):
        self.assertEqual("2026  ·  Movie  ·  On Its Way", rules.short_facts({"date": "2026-03-01", "type": "movie"}, "On Its Way"))


unittest.main()
