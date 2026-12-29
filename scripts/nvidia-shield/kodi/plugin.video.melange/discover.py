"""What the Discover rows hold. Studios and networks are the ones Seerr itself shows."""

TITLES = {
    "trending": "discover/trending",
    "movies": "discover/movies",
    "movies-upcoming": "discover/movies/upcoming",
    "tv": "discover/tv",
    "tv-upcoming": "discover/tv/upcoming",
}
GENRES = {
    "genres-movie": ("discover/genreslider/movie", "discover/movies/genre/%d"),
    "genres-tv": ("discover/genreslider/tv", "discover/tv/genre/%d"),
}
def company_id(path):
    """The studio's or network's number, the last part of its path."""
    return int(path.rsplit("/", 1)[1])


STUDIOS = (
    ("Disney", "/wdrCwmRnLFJhEoH8GSfymY85KHT.png", "discover/movies/studio/2"),
    ("20th Century Studios", "/h0rjX5vjW5r8yEnUBStFarjcLT4.png", "discover/movies/studio/127928"),
    ("Sony Pictures", "/GagSvqWlyPdkFHMfQ3pNq6ix9P.png", "discover/movies/studio/34"),
    ("Warner Bros. Pictures", "/ky0xOc5OrhzkZ1N6KyUxacfQsCk.png", "discover/movies/studio/174"),
    ("Universal", "/8lvHyhjr8oUKOOy2dKXoALWKdp0.png", "discover/movies/studio/33"),
    ("Paramount", "/fycMZt242LVjagMByZOLUGbCvv3.png", "discover/movies/studio/4"),
    ("Pixar", "/1TjvGVDMYsj6JBxOAkUHpPEwLf7.png", "discover/movies/studio/3"),
    ("Dreamworks", "/kP7t6RwGz2AvvTkvnI1uteEwHet.png", "discover/movies/studio/521"),
    ("Marvel Studios", "/hUzeosd33nzE5MCNsZxCGEKTXaQ.png", "discover/movies/studio/420"),
    ("DC", "/2Tc1P3Ac8M479naPp1kYT3izLS5.png", "discover/movies/studio/9993"),
    ("A24", "/1ZXsGaFPgrgS6ZZGS37AqD5uU12.png", "discover/movies/studio/41077"),
)
NETWORKS = (
    ("Netflix", "/wwemzKWzjKYJFfCeiB57q3r4Bcm.png", "discover/tv/network/213"),
    ("Disney+", "/gJ8VX6JSu3ciXHuC2dDGAo2lvwM.png", "discover/tv/network/2739"),
    ("Prime Video", "/ifhbNuuVnlwYy5oXA5VIb2YR8AZ.png", "discover/tv/network/1024"),
    ("Apple TV+", "/4KAy34EHvRM25Ih8wb82AuGU7zJ.png", "discover/tv/network/2552"),
    ("Hulu", "/pqUTCleNUiTLAVlelGxUgWn1ELh.png", "discover/tv/network/453"),
    ("HBO", "/tuomPhY2UtuPTqqFnKMVHvSb724.png", "discover/tv/network/49"),
    ("Discovery+", "/1D1bS3Dyw4ScYnFWTlBOvJXC3nb.png", "discover/tv/network/4353"),
    ("ABC", "/ndAvF4JLsliGreX87jAc9GdjmJY.png", "discover/tv/network/2"),
    ("FOX", "/1DSpHrWyOORkL9N2QHX7Adt31mQ.png", "discover/tv/network/19"),
    ("Cinemax", "/6mSHSquNpfLgDdv6VnOOvC5Uz2h.png", "discover/tv/network/359"),
    ("AMC", "/pmvRmATOCaDykE6JrVoeYxlFHw3.png", "discover/tv/network/174"),
    ("Showtime", "/Allse9kbjiP6ExaQrnSpIhkurEi.png", "discover/tv/network/67"),
    ("Starz", "/8GJjw3HHsAJYwIWKIPBPfqMxlEa.png", "discover/tv/network/318"),
    ("The CW", "/ge9hzeaU7nMtQ4PjkFlc68dGAJ9.png", "discover/tv/network/71"),
    ("NBC", "/o3OedEP0f9mfZr33jz2BfXOUK5.png", "discover/tv/network/6"),
    ("CBS", "/nm8d7P7MJNiBLdgIzUK0gkuEA4r.png", "discover/tv/network/16"),
    ("Paramount+", "/fi83B1oztoS47xxcemFdPMhIzK.png", "discover/tv/network/4330"),
    ("BBC One", "/mVn7xESaTNmjBUyUtGNvDQd3CT1.png", "discover/tv/network/4"),
    ("Cartoon Network", "/c5OC6oVCg6QP4eqzW6XIq17CQjI.png", "discover/tv/network/56"),
    ("Adult Swim", "/9AKyspxVzywuaMuZ1Bvilu8sXly.png", "discover/tv/network/80"),
    ("Nickelodeon", "/ikZXxg6GnwpzqiZbRPhJGaZapqB.png", "discover/tv/network/13"),
    ("Peacock", "/gIAcGTjKKr0KOHL5s4O36roJ8p7.png", "discover/tv/network/3353"),
)
