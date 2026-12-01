CREATE TABLE [dbo].[CustomerDemographics]
(
    [CustomerTypeID] [nchar](10) NOT NULL,
    [CustomerDesc] [nvarchar](MAX) NULL,
    [rowversion] [timestamp] NOT NULL,
    CONSTRAINT [PK_CustomerDemographics] PRIMARY KEY NONCLUSTERED ([CustomerTypeID] ASC)
);
GO
