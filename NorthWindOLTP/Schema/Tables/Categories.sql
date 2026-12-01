CREATE TABLE [dbo].[Categories]
(
    [CategoryID] [int] IDENTITY(1, 1) NOT NULL,
    [CategoryName] [nvarchar](15) NOT NULL,
    [Description] [nvarchar](MAX) NULL,
    [Picture] [image] NULL,
    [rowversion] [timestamp] NOT NULL,
    CONSTRAINT [PK_Categories] PRIMARY KEY CLUSTERED ([CategoryID] ASC)
);
GO

CREATE NONCLUSTERED INDEX [CategoryName] ON [dbo].[Categories] ([CategoryName] ASC);
GO
