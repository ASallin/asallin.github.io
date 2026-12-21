# Code for the blog post on the 2026 group project "Women at work"
# Author: Aurélien Sallin
# Date: December 2026
# Run from the post folder (posts/202612_womenatwork). The import and cleaning
# steps follow the solution of the group project. Data are cached in cache/*.rds;
# set download_data <- TRUE to download them again with Rilostat and WDI.


# CHAPTER 0 ---------------------------------
library(dplyr)
library(tidyr)
library(ggplot2)
library(ggrepel)
library(patchwork)
library(lubridate)

download_data <- FALSE


# CHAPTER 1 ---------------------------------
# Chapter 1: Import the data with Rilostat and WDI

if (download_data) {
  library(Rilostat)
  library(WDI)

  # Labour force participation rate by sex and age (%), annual, national estimates.
  # Women aged 45-54: the ILO age group closest to Goldin's 45-59.
  df_ilostat_womenparticipation <- get_ilostat(
    "EAP_DWAP_SEX_AGE_RT_A",
    time_format = "date",
    type = "both",
    filters = list(
      classif1 = "AGE_10YRBANDS_Y45-54",
      sex = "F",
      timefrom = 1950,
      timeto = 2025
    )
  )

  # GDP per capita (constant 2015 US$)
  df_WorldBank_gdp_capita <- WDI(
    country = "all",
    indicator = c("NY.GDP.PCAP.KD"),
    start = 1960,
    end = 2025,
    extra = TRUE
  )

  saveRDS(df_ilostat_womenparticipation, "cache/ilo.rds")
  saveRDS(df_WorldBank_gdp_capita, "cache/wb.rds")
}

df_ilo <- readRDS("cache/ilo.rds")
df_wb <- readRDS("cache/wb.rds")


# CHAPTER 2 ---------------------------------
# Chapter 2: Clean and merge

# ILO data
# Remove aggregates (codes starting with X)
df_ilo <- df_ilo |>
  filter(!startsWith(ref_area, "X"))

# Count the breaks in series before dropping obs_status
n_breaks <- sum(df_ilo$obs_status == "B", na.rm = TRUE)

# Keep and rename variables, convert time to year
df_ilo <- df_ilo |>
  select(ref_area, ref_area.label, time, obs_value, obs_status) |>
  rename(
    country = ref_area,
    country_name = ref_area.label,
    year = time
  ) |>
  mutate(year = year(as.Date(year))) |>
  arrange(country, year)

# WB data
# Remove aggregates (world, regions, income groups)
df_wb <- df_wb |>
  filter(region != "Aggregates") |>
  filter(!is.na(region))

# Keep and rename variables, log of GDP per capita
df_wb <- df_wb |>
  select(iso3c, country, year, "gdp" = NY.GDP.PCAP.KD) |>
  mutate("gdp_log" = log(gdp)) |>
  filter(iso3c != "") |>
  rename(
    country = iso3c,
    country_name = country
  ) |>
  arrange(country_name, year)

# Merge: inner join, because Goldin's graph needs both variables
df_final <- inner_join(
  df_wb, df_ilo,
  by = c("year", "country")
) |>
  arrange(country, year) |>
  select(-country_name.y) |>
  rename(country_name = country_name.x) |>
  select(-obs_status)

# For the graphs: only country-years where GDP is observed
df <- df_final |>
  filter(!is.na(gdp))

numbers <- list(
  ilo_rows = nrow(df_ilo),
  ilo_countries = n_distinct(df_ilo$country),
  ilo_years = range(df_ilo$year),
  wb_countries = n_distinct(df_wb$country),
  final_rows = nrow(df_final),
  final_rows_no_gdp = sum(is.na(df_final$gdp)),   # country-years in both datasets, but GDP missing
  merged_rows = nrow(df),
  merged_countries = n_distinct(df$country),
  merged_years = range(df$year),
  n_breaks = n_breaks,
  max_flfp = df_ilo |> slice_max(obs_value, n = 1) |> select(country, year, obs_value),
  swiss_1990_91 = df_ilo |> filter(country == "CHE", year %in% 1990:1991) |>
    select(year, obs_value, obs_status)
)


# CHAPTER 3 ---------------------------------
# Chapter 3: Goldin's graph with our data, 1985

theme_blog <- theme_classic() +
  theme(
    plot.title = element_text(size = 14, face = "bold"),
    plot.subtitle = element_text(size = 11, color = "grey30"),
    panel.grid.major.y = element_line(color = "grey90", linewidth = 0.3),
    strip.background = element_blank(),
    strip.text = element_text(size = 11, hjust = 0, face = "bold")
  )

df_1985 <- df |> filter(year == 1985)
numbers$n_1985 <- nrow(df_1985)

p_1985 <- ggplot(df_1985, aes(x = gdp_log, y = obs_value)) +
  geom_smooth(method = "lm", formula = y ~ x + I(x^2), se = FALSE,
              color = "grey40", linewidth = 0.8) +
  geom_point(color = "#0072B2", size = 2) +
  geom_text_repel(aes(label = country), size = 2.8, color = "grey30",
                  segment.color = "grey80", max.overlaps = Inf, seed = 1) +
  scale_x_continuous(breaks = 6:12) +
  scale_y_continuous(limits = c(0, 100), breaks = seq(0, 100, 20)) +
  labs(
    title = "In 1985, our data show only a weak U",
    subtitle = paste0("Labor force participation of women aged 45-54 and GDP per capita, ",
                      numbers$n_1985, " countries"),
    x = "Log of GDP per capita (constant 2015 US$)",
    y = "Participation rate (%)",
    caption = "Quadratic fit. Source: ILO (national estimates), World Bank."
  ) +
  theme_blog

ggsave("cache/goldin_1985.png", p_1985, width = 8, height = 6, dpi = 300, bg = "transparent")


# CHAPTER 3b --------------------------------
# Chapter 3b: Extension. Like Goldin ("c. 1980"), take for each country the
# participation rate of the year closest to 1985 within 1980-1990.
# GDP per capita stays at 1985.

gdp_1985 <- df_wb |>
  filter(year == 1985, !is.na(gdp)) |>
  select(country, gdp_log)

df_window <- df_ilo |>
  filter(abs(year - 1985) <= 5) |>
  mutate(dist = abs(year - 1985)) |>
  slice_min(dist, n = 1, with_ties = FALSE, by = country) |>
  inner_join(gdp_1985, by = "country")

numbers$n_window <- nrow(df_window)
numbers$window_high <- df_window |>
  filter(country %in% c("BDI", "MWI")) |>
  select(country, year, obs_value)

df_compare <- bind_rows(
  df_1985 |> mutate(panel = paste0("1985 only: ", numbers$n_1985, " countries")),
  df_window |> mutate(panel = paste0("Closest year, 1980-1990: ", numbers$n_window, " countries"))
) |>
  mutate(
    panel = factor(panel, levels = unique(panel)),
    new = if_else(country %in% df_1985$country, "In the 1985 data", "Added by the window")
  )

p_window <- ggplot(df_compare, aes(x = gdp_log, y = obs_value)) +
  geom_smooth(method = "lm", formula = y ~ x + I(x^2), se = FALSE,
              color = "grey40", linewidth = 0.8) +
  geom_point(aes(color = new), size = 1.8, alpha = 0.8) +
  facet_wrap(~panel, nrow = 1) +
  scale_color_manual(values = c("In the 1985 data" = "#0072B2", "Added by the window" = "#D55E00"),
                     breaks = c("In the 1985 data", "Added by the window")) +
  scale_x_continuous(breaks = 6:12) +
  scale_y_continuous(limits = c(0, 100), breaks = seq(0, 100, 20)) +
  labs(
    title = "A clearer U emerges if we add more countries",
    subtitle = "Participation of women aged 45-54 against GDP per capita in 1985",
    x = "Log of GDP per capita, 1985 (constant 2015 US$)",
    y = "Participation rate (%)",
    color = NULL,
    caption = "Quadratic fits. Source: ILO (national estimates), World Bank."
  ) +
  theme_blog +
  theme(legend.position = "bottom")

ggsave("cache/goldin_1985_window.png", p_window, width = 11, height = 5.2, dpi = 300, bg = "transparent")


# CHAPTER 4 ---------------------------------
# Chapter 4: Change over time. Countries in the data since 1970 versus
# countries that joined later. Same rule as the 1985 extension: for each
# period, the year closest to its centre (+-5 years), GDP of the centre year.

centres <- c(1970, 1990, 2010, 2020)

pick_window <- function(c0) {
  gdp_c <- df_wb |>
    filter(year == c0, !is.na(gdp)) |>
    select(country, gdp_log)
  df_ilo |>
    filter(abs(year - c0) <= 5) |>
    mutate(dist = abs(year - c0)) |>
    slice_min(dist, n = 1, with_ties = FALSE, by = country) |>
    inner_join(gdp_c, by = "country") |>
    mutate(centre = c0)
}

df_time <- bind_rows(lapply(centres, pick_window))

# Countries observed around 1970, and those of them observed in all four periods
around_1970 <- df_time |> filter(centre == 1970) |> pull(country)
since_1970 <- df_time |>
  filter(country %in% around_1970) |>
  count(country) |>
  filter(n == length(centres)) |>
  pull(country)

lab_old <- paste0("In the data since 1970 (57 countries)")
lab_new <- "The same countries plus those that joined later"

# Two groups: the countries in the data since 1970, and the same countries
# plus those that joined after 1970. Countries seen around 1970 but missing
# later are left out of both. Around 1970 both groups are identical, so the
# second group starts in 1990.
df_time <- bind_rows(
  df_time |> filter(country %in% since_1970) |> mutate(group = lab_old),
  df_time |> filter(country %in% since_1970 | !country %in% around_1970, centre > 1970) |>
    mutate(group = lab_new)
) |>
  mutate(group = factor(group, levels = c(lab_old, lab_new)),
         panel = paste("Around", centre))

numbers$n_around_1970 <- length(around_1970)
numbers$n_since_1970 <- length(since_1970)

# Per group and period: countries, mean participation, median GDP, poor countries
numbers$time_groups <- df_time |>
  summarise(n = n(),
            mean_part = mean(obs_value),
            median_gdp = exp(median(gdp_log)),
            n_poor = sum(gdp_log < log(2000)),   # GDP per capita below 2,000 US$
            .by = c(group, centre)) |>
  arrange(group, centre)

# Bottom of the fitted U, per group and period
numbers$time_curve <- df_time |>
  group_by(group, centre) |>
  group_modify(\(d, k) {
    m <- lm(obs_value ~ gdp_log + I(gdp_log^2), data = d)
    b <- coef(m)
    tibble(b2 = b[[3]], p_b2 = summary(m)$coefficients[3, 4],
           min_fit = if (b[[3]] > 0) predict(m, tibble(gdp_log = -b[[2]] / (2 * b[[3]]))) else NA_real_)
  }) |>
  ungroup()

group_cols <- setNames(c("#D55E00", "grey45"), c(lab_old, lab_new))
ref_1970 <- df_time |> filter(centre == 1970, group == lab_old) |> select(-group, -panel)

# Blog: small multiples, one row per group (row label above the row),
# one column per period
time_row <- function(g) {
  d <- df_time |> filter(group == g)
  p <- ggplot(d, aes(x = gdp_log, y = obs_value)) +
    geom_smooth(data = ref_1970, method = "lm", formula = y ~ x + I(x^2), se = FALSE,
                color = "#D55E00", linetype = "dashed", linewidth = 0.6) +
    geom_point(size = 1.2, alpha = 0.55, color = group_cols[[g]]) +
    geom_smooth(method = "lm", formula = y ~ x + I(x^2), se = FALSE, linewidth = 1,
                color = group_cols[[g]]) +
    facet_wrap(~panel, nrow = 1, drop = FALSE) +
    scale_x_continuous(limits = range(df_time$gdp_log)) +
    scale_y_continuous(limits = c(0, 100), breaks = seq(0, 100, 25)) +
    labs(subtitle = g, x = "Log of GDP per capita (constant 2015 US$)",
         y = "Participation rate (%)") +
    theme_blog +
    theme(plot.subtitle = element_text(size = 12, face = "bold", color = group_cols[[g]]))
  if (g == lab_new) {
    # around 1970 both groups are identical: this panel only shows the 1970 curve
    p <- p + geom_text(data = tibble(panel = "Around 1970"),
                       aes(x = 8.4, y = 16, label = "the 1970 curve"),
                       inherit.aes = FALSE, size = 3.3, color = "#D55E00")
  }
  p
}

p_time <- (time_row(lab_old) + labs(x = NULL)) / time_row(lab_new) +
  plot_layout(axis_titles = "collect") +
  plot_annotation(
    title = "The curve moved up for the countries there since 1970",
    subtitle = "Women aged 45-54. Dashed: the 1970 curve of the countries in the data since 1970",
    caption = "Year closest to each centre (+-5 years), GDP of the centre year. Quadratic fits. Source: ILO, World Bank.",
    theme = theme_blog
  )

ggsave("cache/goldin_over_time.png", p_time, width = 11, height = 6.6, dpi = 300, bg = "transparent")


# CHAPTER 5 ---------------------------------
# Chapter 5: Switzerland and its neighbours

neighbours <- c(CHE = "Switzerland", DEU = "Germany", FRA = "France", ITA = "Italy", AUT = "Austria")

df_swiss <- df_ilo |>
  filter(country %in% names(neighbours)) |>
  mutate(country = neighbours[country])

numbers$swiss <- df_swiss |>
  filter(year %in% c(1970, 1980, 1990, 1991, 2000, 2020, 2024, 2025)) |>
  select(country, year, obs_value) |>
  arrange(country, year)

# Country colours, close to each flag
swiss_cols <- c(Switzerland = "#D52B1E", Austria = "#E8888A", Germany = "#3A3A3A",
                France = "#0055A4", Italy = "#008C45")

# Last measurement per country, for the labels at the end of each line
swiss_last <- df_swiss |>
  slice_max(year, n = 1, by = country) |>
  mutate(label = paste0(country, " ", sprintf("%.1f", obs_value), "%",
                        if_else(year < max(df_swiss$year), paste0(" (", year, ")"), ""))) |>
  arrange(desc(obs_value))

# Spread the labels vertically so that they keep at least `gap` points apart
gap <- 4.4
y_lab <- swiss_last$obs_value
for (it in 1:200) {
  for (i in seq_len(length(y_lab) - 1)) {
    d <- y_lab[i] - y_lab[i + 1]
    if (d < gap) { y_lab[i] <- y_lab[i] + (gap - d) / 2; y_lab[i + 1] <- y_lab[i + 1] - (gap - d) / 2 }
  }
}
swiss_last$y_lab <- y_lab

# Small flags, drawn as rectangles (x in years, y in percentage points)
x_end <- max(df_swiss$year)
fx <- x_end + 2.2; fw <- 3.2; fh <- 2.9
stripes <- function(cols, dir) {
  k <- length(cols)
  if (dir == "v") tibble(xmin = fx + (0:(k - 1)) * fw / k, xmax = fx + (1:k) * fw / k,
                         ymin = -fh / 2, ymax = fh / 2, fill = cols)
  else tibble(xmin = fx, xmax = fx + fw, ymin = fh / 2 - (1:k) * fh / k,
              ymax = fh / 2 - (0:(k - 1)) * fh / k, fill = cols)
}
flag_parts <- list(
  France  = stripes(c("#0055A4", "white", "#EF4135"), "v"),
  Italy   = stripes(c("#008C45", "white", "#CD212A"), "v"),
  Germany = stripes(c("black", "#DD0000", "#FFCE00"), "h"),
  Austria = stripes(c("#C8102E", "white", "#C8102E"), "h"),
  Switzerland = bind_rows(
    tibble(xmin = fx, xmax = fx + fw, ymin = -fh / 2, ymax = fh / 2, fill = "#D52B1E"),
    tibble(xmin = fx + fw * 0.42, xmax = fx + fw * 0.58, ymin = -fh * 0.32, ymax = fh * 0.32, fill = "white"),
    tibble(xmin = fx + fw * 0.30, xmax = fx + fw * 0.70, ymin = -fh * 0.09, ymax = fh * 0.09, fill = "white")
  )
)
df_flags <- bind_rows(lapply(names(flag_parts), \(k) mutate(flag_parts[[k]], country = k))) |>
  left_join(select(swiss_last, country, y_lab), by = "country") |>
  mutate(ymin = ymin + y_lab, ymax = ymax + y_lab, part = row_number())
df_frames <- swiss_last |>
  transmute(xmin = fx, xmax = fx + fw, ymin = y_lab - fh / 2, ymax = y_lab + fh / 2)

p_swiss <- ggplot(df_swiss, aes(x = year, y = obs_value, color = country)) +
  geom_vline(xintercept = 1991, linetype = "dashed", color = "grey60") +
  geom_line(linewidth = 0.9) +
  geom_point(size = 1) +
  geom_segment(data = swiss_last, aes(x = year + 0.4, xend = fx - 0.4, y = obs_value, yend = y_lab),
               color = "grey75", linewidth = 0.3) +
  geom_rect(data = df_flags, aes(xmin = xmin, xmax = xmax, ymin = ymin, ymax = ymax, group = part),
            fill = df_flags$fill, inherit.aes = FALSE) +
  geom_rect(data = df_frames, aes(xmin = xmin, xmax = xmax, ymin = ymin, ymax = ymax),
            fill = NA, color = "grey70", linewidth = 0.2, inherit.aes = FALSE) +
  geom_text(data = swiss_last, aes(x = fx + fw + 0.8, y = y_lab, label = label),
            hjust = 0, size = 3.3, fontface = "bold") +
  scale_x_continuous(breaks = seq(1960, 2020, 10), expand = expansion(mult = c(0.02, 0.30))) +
  coord_cartesian(clip = "off") +
  annotate("text", x = 1991.5, y = 25, hjust = 0, size = 3.2, color = "grey40",
           label = "1991: Swiss census replaced\nby the Labour Force Survey") +
  scale_color_manual(values = swiss_cols) +
  scale_y_continuous(limits = c(20, 100), breaks = seq(20, 100, 20)) +
  labs(
    title = "Switzerland is level with most of its neighbors; Italy is still far behind",
    subtitle = paste0("Labor force participation of women aged 45-54. Labels: last value (", max(df_swiss$year), ")"),
    x = NULL, y = "Participation rate (%)", color = NULL,
    caption = "Census years are connected by straight lines. Source: ILO (national estimates)."
  ) +
  theme_blog +
  theme(legend.position = "none")

ggsave("cache/switzerland.png", p_swiss, width = 8, height = 5, dpi = 300, bg = "transparent")


# CHAPTER 6 ---------------------------------
# Chapter 6: Square versions for the LinkedIn carousel (white background)
dir.create("carousel", showWarnings = FALSE)

# 1985 with the window (closest year 1980-1990), all 112 countries in one panel
p_window_all <- ggplot(df_window, aes(x = gdp_log, y = obs_value)) +
  geom_smooth(method = "lm", formula = y ~ x + I(x^2), se = FALSE,
              color = "grey40", linewidth = 0.8) +
  geom_point(color = "#0072B2", size = 2, alpha = 0.8) +
  geom_text_repel(aes(label = country), size = 2.2, color = "grey40",
                  segment.color = "grey85", max.overlaps = 20, seed = 1) +
  scale_x_continuous(breaks = 5:12) +
  scale_y_continuous(limits = c(0, 100), breaks = seq(0, 100, 20)) +
  labs(x = "Log of GDP per capita, 1985 (constant 2015 US$)",
       y = "Participation rate (%)",
       caption = paste0(numbers$n_window, " countries, closest year 1980-1990. ",
                        "Quadratic fit. Source: ILO, World Bank.")) +
  theme_blog
ggsave("carousel/goldin_1985_window_li.png", p_window_all,
       width = 6, height = 5.2, dpi = 250, bg = "white")
# LinkedIn: Switzerland and its neighbours, without the 1991 break line and note
p_swiss_li <- p_swiss
p_swiss_li$layers <- Filter(\(l) !inherits(l$geom, "GeomVline") &&
                              !any(grepl("1991", unlist(l$aes_params$label))), p_swiss_li$layers)
ggsave("carousel/switzerland_li.png", p_swiss_li + labs(title = NULL, subtitle = NULL),
       width = 6, height = 4.6, dpi = 250, bg = "white")

saveRDS(numbers, "cache/numbers.rds")
print(numbers)

# End of code
